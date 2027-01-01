// lib/repositories/firebase/modules/message_query_module.dart

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/repositories/firebase/dtos/message_dto.dart';
import 'package:butlery/models/messaging/message.dart';
import 'package:butlery/models/messaging/poll.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';

/// Message query module for read-only message operations.
class MessageQueryModule {
  final CollectionReference<Map<String, dynamic>> messagesRef;

  final Stream<QuerySnapshot<Map<String, dynamic>>> Function(String)? _votes;

  MessageQueryModule({
    required this.messagesRef,
    Stream<QuerySnapshot<Map<String, dynamic>>> Function(String)? voteSnapshots,
  }) : _votes = voteSnapshots;

  Stream<QuerySnapshot<Map<String, dynamic>>> _watchVotes(String id) =>
      _votes?.call(id) ?? _pollVotesRef(id).snapshots();

  /// Ceiling on how many poll subcollections one page of messages may subscribe
  /// to at once. A conversation of nothing but polls would otherwise open one
  /// live listener per message; a page holds 50, and a screen showing more than
  /// this many open polls is not a case worth paying for.
  static const int maxHydratedPolls = 20;

  CollectionReference<Map<String, dynamic>> _pollVotesRef(String messageId) =>
      messagesRef.doc(messageId).collection(FirestoreCollections.pollVotes);

  /// Stream conversation messages with real-time updates.
  ///
  /// [historyStart] MUST be passed for a group conversation: it is the caller's
  /// `memberSince` stamp, and `firestore.rules` refuses any message sent before
  /// it (BUT-1838). This is not a display filter — a query that returns even
  /// ONE document the rules refuse fails ENTIRELY, so omitting it turns a group
  /// chat into a permission error rather than a slightly-too-long history.
  Stream<List<Message>> getConversationMessages({
    required String conversationId,
    DateTime? historyStart,
    int limit = 50,
  }) {
    try {
      AppLogger.info(
        '🔍 [MessageQuery] Creating message stream for conversationId: ${conversationId.maskedConversationId}',
      );
      var query = messagesRef.where(
        'conversationId',
        isEqualTo: conversationId,
      );
      if (historyStart != null) {
        query = query.where(
          'sentAt',
          isGreaterThanOrEqualTo: Timestamp.fromDate(historyStart),
        );
      }
      // A range and an orderBy on the SAME field, so the existing
      // `conversationId ASC + sentAt` composite index covers this unchanged.
      final pages = query
          .orderBy('sentAt', descending: true)
          .limit(limit)
          .snapshots()
          .map((snapshot) {
            AppLogger.debug(
              '📬 [MessageQuery] Stream update: ${snapshot.docs.length} messages for conversation ${conversationId.maskedConversationId}',
            );
            final messages = snapshot.docs
                .map((doc) => MessageDto.fromFirestore(doc))
                .toList()
                .reversed // Reverse to show oldest first
                .toList();
            return messages;
          });
      return _withLivePollVotes(pages);
    } catch (e) {
      AppLogger.error(
        '❌ [MessageQuery] Failed to get messages for conversation '
        '${conversationId.maskedConversationId}',
        e,
      );
      return const Stream.empty();
    }
  }

  /// Get paginated messages for conversation.
  Future<List<Message>> getConversationMessagesPage({
    required String conversationId,
    DateTime? historyStart,
    int limit = 50,
    DateTime? startAfter,
  }) async {
    try {
      var query = messagesRef.where(
        'conversationId',
        isEqualTo: conversationId,
      );
      // Same rules constraint as the stream above — see its comment.
      if (historyStart != null) {
        query = query.where(
          'sentAt',
          isGreaterThanOrEqualTo: Timestamp.fromDate(historyStart),
        );
      }
      query = query.orderBy('sentAt', descending: true);

      if (startAfter != null) {
        query = query.startAfter([Timestamp.fromDate(startAfter)]);
      }

      final snapshot = await query.limit(limit).get();

      return _hydratePollVotes(
        snapshot.docs
            .map((doc) => MessageDto.fromFirestore(doc))
            .toList()
            .reversed // Reverse to show oldest first
            .toList(),
      );
    } catch (e) {
      AppLogger.error(
        'Failed to get messages page for conversation '
        '${conversationId.maskedConversationId}',
        e,
      );
      return [];
    }
  }

  /// Get a single message by ID.
  Future<Message?> getMessage(String messageId) async {
    try {
      final doc = await messagesRef.doc(messageId).get();
      if (doc.exists) {
        // Hydration matters here beyond display: `MessagingService.closePoll`
        // reads the poll through this method and picks the winner by vote
        // count.
        //
        // Note what this does NOT mean. The cap below cannot reach this path:
        // the list here holds ONE message, so `.take(maxHydratedPolls)` is a
        // no-op, and a poll's close is hydrated however far down the chat it
        // sits. Nor would an unhydrated poll close on the first option —
        // `Poll.leader` returns null once every option reads zero votes, so
        // it writes no plan at all. Both claims were made in this file and both
        // were false; they cost a ticket that specified a guard against a state
        // the code cannot enter (BUT-1883, measured 2026-08-20).
        return (await _hydratePollVotes([MessageDto.fromFirestore(doc)])).first;
      }
      return null;
    } catch (e) {
      AppLogger.error('Failed to get message: $messageId', e);
      return null;
    }
  }

  // ─── Poll-vote hydration (BUT-1832) ──────────────────────────────────────
  //
  // Votes are stored at `messages/{messageId}/poll_votes/{voterUid}`, not in
  // `metadata.poll.options[].voterIds` on the message, because only a message's
  // SENDER may update the message — which denied the vote to every participant
  // except the poll's own author. Moving the write does not move the READ: the
  // poll widget, `Poll.totalVotes` and `closePoll`'s winner resolution all read
  // `voterIds`, so this module folds the subcollection back into that shape
  // before handing a Message out. Everything above the repository therefore
  // sees exactly what it saw before, which is why the change stops here.
  //
  // Anything that RENDERS a poll message must hydrate. An unhydrated poll is
  // not a rendering nit — it shows "0 röster" over real votes.
  //
  // The harm is a DISPLAY harm, and it is worth stating precisely because the
  // wrong version of this sentence lived here for days: the close button is
  // still drawn on a poll showing "0 röster", the close then re-reads the
  // message on its own uncapped path and resolves the REAL winner, and a recipe
  // lands in the week's plan that the creator was never shown a vote for. The
  // write is correct; the screen that led to it was not.
  //
  // `searchMessages` below is the deliberate exception and stays unhydrated: its
  // only callers are the service (no view, viewmodel or widget calls
  // it) and "rensa chatt", which deletes rather than draws. If a search UI ever
  // lands, route it through `_hydratePollVotes` — that is the day this carve-out
  // stops being true.

  bool _isPoll(Message message) => message.metadata?['poll'] is Map;

  // Selected from the TAIL, not the head. Both callers hand this list oldest
  // first, so taking the first N kept the OLDEST polls and dropped the newest —
  // i.e. the ones at the bottom of the chat the user is actually looking at.
  // Those rendered "0 röster" over real votes, which is the exact symptom the
  // comment above says must not happen, and the cap's own justification ("a
  // screen showing more than this many open polls") argues for the visible end.
  ({List<String> kept, List<String> capped}) _pollIds(List<Message> messages) {
    final all = messages.reversed
        .where(_isPoll)
        .map((m) => m.id)
        .toList(growable: false);
    if (all.length <= maxHydratedPolls) {
      return (kept: all, capped: const <String>[]);
    }
    final capped = all.sublist(maxHydratedPolls);
    // The cap used to exclude polls in total silence, so "0 röster over real
    // votes" had no signal at all. This is `warning`, which writes to the local
    // log only — the on-screen marker is what a user or a report actually sees.
    // Counts only, no ids: a conversation id would be two raw uids on a DM.
    AppLogger.warning(
      'Poll-vote hydration capped at $maxHydratedPolls; '
      '${capped.length} poll(s) left unread on this page',
    );
    return (kept: all.sublist(0, maxHydratedPolls), capped: capped);
  }

  /// optionId -> voter uids, from one poll's `poll_votes` rows.
  Map<String, List<String>> _tally(QuerySnapshot<Map<String, dynamic>> snap) {
    final byOption = <String, List<String>>{};
    for (final doc in snap.docs) {
      // The doc id is the voter (the rule pins it there); `voterId` is the
      // field copy the erasure sweep queries on. Prefer the id — it is the one
      // the rule guarantees.
      final voterId = doc.id;
      final optionIds = doc.data()['optionIds'];
      if (optionIds is! List) continue;
      for (final optionId in optionIds.whereType<String>()) {
        (byOption[optionId] ??= <String>[]).add(voterId);
      }
    }
    return byOption;
  }

  /// Replace each option's `voterIds` with the tally, leaving every other key
  /// on the message untouched. Fails OPEN toward the stored message: an
  /// unexpected shape returns the message unchanged rather than blanking a
  /// poll nobody could then read.
  Message _merge(Message message, Map<String, List<String>> byOption) {
    final metadata = message.metadata;
    if (metadata == null) return message;
    final poll = metadata['poll'];
    if (poll is! Map) return message;
    final options = poll['options'];
    if (options is! List) return message;
    // The three early returns above are the fail-open shapes, and they leave
    // the marker UNSET, i.e. `ok`. For the first two — no metadata, no poll map
    // — that is right: there is no poll, so no tally to be wrong about.
    //
    // The THIRD is a genuine gap, named rather than papered over: a poll whose
    // `options` is not a List is still a poll to `_isPoll`, so the widget draws
    // it, reads no votes, and offers the creator a close button on a tally that
    // was never read. `Poll.leader` then writes no plan, so the harm stops
    // at a burnt poll rather than a wrong recipe — which is why this is a note
    // and not a guard. Only a malformed stored document reaches it.

    final rebuiltOptions = options.map((option) {
      if (option is! Map) return option;
      final copy = Map<String, dynamic>.from(option);
      final optionId = copy['id'];
      copy['voterIds'] = optionId is String
          ? (byOption[optionId] ?? const <String>[])
          : const <String>[];
      return copy;
    }).toList();

    final rebuiltPoll = Map<String, dynamic>.from(poll)
      ..['options'] = rebuiltOptions;
    final rebuiltMetadata = Map<String, dynamic>.from(metadata)
      ..['poll'] = rebuiltPoll
      // Sibling of `poll`, never inside it: the poll map is the shape Firestore
      // persists, and this is an in-memory read state.
      ..[PollVoteHydration.metadataKey] = PollVoteHydration.ok.name;

    return message.copyWith(metadata: rebuiltMetadata);
  }

  /// Stamp a poll the tally never reached, so the UI can tell "no votes" from
  /// "no answer". Leaves `voterIds` exactly as stored — blanking them would be
  /// the fail-closed mistake this module already corrected once.
  Message _markUnread(Message message, PollVoteHydration state) {
    final metadata = message.metadata;
    if (metadata == null) return message;
    return message.copyWith(
      metadata: Map<String, dynamic>.from(metadata)
        ..[PollVoteHydration.metadataKey] = state.name,
    );
  }

  /// One-shot hydration for the non-streaming readers.
  Future<List<Message>> _hydratePollVotes(List<Message> messages) async {
    final ids = _pollIds(messages);
    if (ids.kept.isEmpty && ids.capped.isEmpty) return messages;

    final tallies = <String, Map<String, List<String>>>{};
    await Future.wait(
      ids.kept.map((id) async {
        try {
          tallies[id] = _tally(await _pollVotesRef(id).get());
        } catch (e) {
          // A failed tally must not take the whole page down with it: the
          // messages are the payload, the votes are an overlay. It is no longer
          // SILENT, though — the message is stamped `failed` below, so the UI
          // can refuse to act on a tally it never received.
          AppLogger.warning('Could not read poll votes for message $id: $e');
        }
      }),
    );

    return _applyVotes(messages, tallies, ids.capped.toSet());
  }

  List<Message> _applyVotes(
    List<Message> messages,
    Map<String, Map<String, List<String>>> tallies,
    Set<String> capped,
  ) {
    return messages.map((m) {
      if (tallies.containsKey(m.id)) return _merge(m, tallies[m.id]!);
      if (capped.contains(m.id)) {
        return _markUnread(m, PollVoteHydration.capped);
      }
      // A poll that was in `kept` but is absent from `tallies` is one whose
      // read threw. Anything else here is not a poll at all.
      if (_isPoll(m)) return _markUnread(m, PollVoteHydration.failed);
      return m;
    }).toList();
  }

  /// Each page listener owns one subscription per visible poll. Ordinary
  /// messages only replace the page, keeping the latest confirmed tallies.
  Stream<List<Message>> _withLivePollVotes(Stream<List<Message>> pages) =>
      Stream.multi((out) {
        final streams =
            <String, StreamSubscription<Map<String, List<String>>>>{};
        final tallies = <String, Map<String, List<String>>>{};
        final waiting = <String>{};
        var capped = <String>{};
        var messages = <Message>[];

        void emit() {
          if (waiting.isNotEmpty || out.isClosed) return;
          out.add(_applyVotes(messages, tallies, capped));
        }

        void forget(String id) {
          unawaited(streams.remove(id)?.cancel());
          tallies.remove(id);
          waiting.remove(id);
        }

        void follow(String id) {
          void failed(Object error, StackTrace stack) {
            // Preserve stored voters and retry a failed listener with the next
            // page. Failure is distinct from a confirmed empty vote collection.
            AppLogger.warning('Poll votes stream failed: $error');
            forget(id);
            emit();
          }

          try {
            streams[id] = _watchVotes(id)
                .map(_tally)
                .listen(
                  (value) {
                    tallies[id] = value;
                    waiting.remove(id);
                    emit();
                  },
                  onError: failed,
                  onDone: () {
                    streams.remove(id);
                    if (waiting.remove(id)) emit();
                  },
                );
          } catch (error, stack) {
            failed(error, stack);
          }
        }

        final source = pages.listen(
          (page) {
            messages = page;
            final ids = _pollIds(page);
            capped = ids.capped.toSet();
            final kept = ids.kept.toSet();
            for (final id in streams.keys.toSet().difference(kept)) {
              forget(id);
            }
            tallies.removeWhere((id, _) => !kept.contains(id));
            final added = kept.difference(streams.keys.toSet());
            waiting.addAll(added);
            if (added.isEmpty) emit();
            for (final id in added) {
              follow(id);
            }
          },
          onError: (Object error, StackTrace stack) {
            for (final id in streams.keys.toList()) {
              forget(id);
            }
            messages = [];
            tallies.clear();
            out.addError(error, stack);
          },
          onDone: out.close,
        );
        out.onCancel = () async {
          await Future.wait([
            source.cancel(),
            for (final sub in streams.values) sub.cancel(),
          ]);
          streams.clear();
          tallies.clear();
        };
      });

  /// Search messages in conversation (simplified implementation).
  /// [historyStart] carries the same obligation as the two readers above: for
  /// a group conversation `firestore.rules` refuses anything sent before the
  /// caller joined, and one refused document fails the WHOLE query. Omitting it
  /// made search look empty and made "rensa chatt" report success having
  /// deleted nothing, for exactly the members who joined late.
  Future<List<Message>> searchMessages({
    required String conversationId,
    required String query,
    DateTime? historyStart,
    int limit = 20,
  }) async {
    try {
      // Firestore doesn't support full-text search natively
      // This is a simplified implementation that searches in content
      // In production, consider using Algolia or similar

      var searchQuery = messagesRef.where(
        'conversationId',
        isEqualTo: conversationId,
      );
      if (historyStart != null) {
        searchQuery = searchQuery.where(
          'sentAt',
          isGreaterThanOrEqualTo: Timestamp.fromDate(historyStart),
        );
      }
      final messages = await searchQuery
          .orderBy('sentAt', descending: true)
          .limit(limit * 3) // Get more to filter
          .get();

      final lowerQuery = query.toLowerCase();
      return messages.docs
          .map((doc) => MessageDto.fromFirestore(doc))
          .where(
            (message) => message.content.toLowerCase().contains(lowerQuery),
          )
          .take(limit)
          .toList();
    } catch (e) {
      AppLogger.error(
        'Failed to search messages in conversation '
        '${conversationId.maskedConversationId}',
        e,
      );
      return [];
    }
  }
}
