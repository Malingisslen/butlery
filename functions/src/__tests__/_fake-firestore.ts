/**
 * BUT-1838: an in-memory Firestore double for the chat-group unit suites.
 *
 * The suites it serves all assert the same class of property: WHICH documents
 * an operation touched, and WHAT is left in them afterwards. A recording stub that only
 * pushes payloads into an array cannot answer the second half — the repo's own
 * lesson is that a fake which RE-DERIVES the intended effect, instead of
 * APPLYING the recorded write, makes the whole write vacuous. So this one
 * applies the payload: dot-path keys address a single literal key, `arrayRemove`
 * really shrinks the array, `FieldValue.delete()` really removes the map entry,
 * and an unrecognised sentinel THROWS rather than being silently stored.
 *
 * **What it is faithful to**, deliberately, because each one is load-bearing
 * somewhere in these suites:
 *  - `update()` on a MISSING document rejects with grpc code 5, like the real
 *    SDK. A double that silently no-ops there hides every NOT_FOUND poison-pill.
 *  - a transaction buffers its writes and applies them only after the callback
 *    RESOLVES, so a denial thrown mid-transaction leaves nothing behind — which
 *    is exactly what the "a denied removal writes nothing" cases assert. The
 *    update-target existence check runs before anything is applied, so a failing
 *    transaction is all-or-nothing.
 *  - a transactional read does NOT see that transaction's own pending writes.
 *  - an unmodelled method throws by name instead of answering.
 *
 * **What it is NOT**: it evaluates no security rules, it has no isolation,
 * contention or abort (a retry happens only when `retryTransactions` asks),
 * and its query primitive is "the direct children of this collection" (or,
 * for `collectionGroup`, every document whose own collection has that id),
 * optionally `.limit()`ed, `.select()`ed, and filtered by `==`, `array-contains` or a
 * `>=`/`<` bound on `FieldPath.documentId()` — no ordering, no other ranges, no indexes, so a query that would need a composite index
 * in production answers happily here. Nothing may be cited as evidence about
 * concurrency or index coverage; both live on the emulator lane.
 */

import { FieldPath, FieldValue, Firestore, Timestamp } from "firebase-admin/firestore";

export type FakeDoc = Record<string, unknown>;

export interface FakeWrite {
  op: "set" | "update" | "delete" | "merge";
  path: string;
  /** The payload exactly as the caller passed it, sentinels UNRESOLVED. */
  data?: FakeDoc;
}

export interface FakeFirestoreOptions {
  /** Return true to make `delete()` on that path reject (grpc code 13). */
  failDeleteAt?: (path: string) => boolean;
  /**
   * Return true to make an update of that path reject, in a transaction or
   * not (grpc code 13), its message holding the path as Firestore's does.
   */
  failUpdateAt?: (path: string) => boolean;
  /** Make every `collection().add()` reject. */
  failAdds?: boolean;
  /** The value every `serverTimestamp()` sentinel resolves to. */
  now?: Timestamp;
  /**
   * Runs every transaction callback this many times, applying only the LAST
   * run's buffered writes, as Firestore does on a contended commit. Default 1.
   * Without it a fix that exists because the closure re-runs cannot be proven:
   * the callback ran once, so reverting the fix stayed green.
   */
  retryTransactions?: number;
  /**
   * Called after each run that is followed by a retry (never after the last),
   * with that run's 1-based number and the store. Mutate the store here to play
   * the concurrent writer that made the first attempt conflict; the next run
   * then reads the changed state.
   */
  onTransactionAttempt?: (attempt: number, store: FakeFirestore) => void;
}

export interface FakeDocSnap {
  id: string;
  exists: boolean;
  ref: FakeDocRef;
  data(): FakeDoc | undefined;
  get(field: string): unknown;
}

export interface FakeDocRef {
  id: string;
  path: string;
  /** The containing collection; its `parent` is null for a top-level one. */
  readonly parent: { id: string; path: string; parent: FakeDocRef | null };
  collection(name: string): FakeColRef;
  get(): Promise<FakeDocSnap>;
  set(data: FakeDoc, options?: unknown): Promise<void>;
  update(data: FakeDoc): Promise<void>;
  delete(): Promise<void>;
}

export interface FakeQuery {
  limit(n: number): FakeQuery;
  /** `documentId()` only; any other field throws. */
  orderBy(field: string | FieldPath, direction?: "asc" | "desc"): FakeQuery;
  /** The rows after [snap] in the query's order. */
  startAfter(snap: { ref: { path: string } }): FakeQuery;
  /**
   * PROJECTS, like the real thing: after `select(...f)` a snapshot's `data()`
   * holds only `f` (`{}` for the field-less form) and `get()` returns
   * `undefined` for anything unselected. `ref`, `id` and `exists` are
   * untouched. Modelled rather than passed through because this file's whole
   * contract is that an unmodelled call throws by name instead of answering
   * wrong — a pass-through would have been the one place it answers wrong
   * quietly, and every suite inheriting this fake would carry that.
   */
  select(...fields: string[]): FakeQuery;
  /**
   * Only `==`, `array-contains`, `<` on a string and a `>=`/`<` document-id
   * bound are modelled;
   * anything else throws.
   */
  where(field: string | FieldPath, op: string, value: unknown): FakeQuery;
  get(): Promise<{ size: number; empty: boolean; docs: FakeDocSnap[] }>;
}

export interface FakeColRef extends FakeQuery {
  path: string;
  doc(id?: string): FakeDocRef;
  add(data: FakeDoc): Promise<FakeDocRef>;
  /** Direct children, including a gone document that still has rows below. */
  listDocuments(): Promise<FakeDocRef[]>;
}

interface Pending {
  op: "set" | "update" | "delete" | "merge";
  path: string;
  data?: FakeDoc;
}

/**
 * `set(data, {merge:true})` would be applied as a destructive overwrite, and
 * the `as unknown as Firestore` handle hides that from the type checker.
 */
function rejectSetOptions(options: unknown): void {
  if (options !== undefined) {
    throw new Error(
      "fake-firestore: set() with SetOptions (merge / mergeFields) is not modelled — teach the fake about it",
    );
  }
}

/**
 * `{merge: true}` over top-level keys whose values are not maps, the one
 * merge shape modelled: it is an update that creates a missing document.
 * A nested map would be deep-merged by Firestore and replaced here, so it
 * still throws through `rejectSetOptions`.
 */
function isFlatMerge(options: unknown, data: FakeDoc): boolean {
  if (options === null || typeof options !== "object") return false;
  const keys = Object.keys(options as object);
  if (keys.length !== 1 || (options as { merge?: unknown }).merge !== true) return false;
  return Object.entries(data).every(([k, v]) => !k.includes(".") && !(
    v !== null && typeof v === "object" &&
    (v.constructor === Object || v.constructor === undefined)));
}

/** grpc NOT_FOUND, the code `retry:true` handlers branch on. */
function notFound(path: string): Error {
  return Object.assign(
    new Error(`fake-firestore: no document to update at ${path}`),
    { code: 5 },
  );
}

/**
 * Clones plain containers and passes CLASS INSTANCES through untouched — a
 * `Timestamp` deep-cloned into an object literal stops being a Timestamp, and
 * half these assertions compare stamps by identity.
 */
function clone(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(clone);
  if (
    value !== null &&
    typeof value === "object" &&
    (value.constructor === Object || value.constructor === undefined)
  ) {
    const out: FakeDoc = {};
    for (const [k, v] of Object.entries(value as FakeDoc)) out[k] = clone(v);
    return out;
  }
  return value;
}

/**
 * Names the FieldValue transform a value is, or null when it is ordinary data.
 *
 * Dispatches on the constructor name because that is what the installed SDK
 * exposes (`ArrayUnionTransform.elements` is a public own property). Anything
 * that IS a FieldValue but is not one of the five recognised shapes throws:
 * silently storing a sentinel would make a write assertion pass while the
 * production write did something else entirely.
 */
function transformKind(value: unknown): string | null {
  if (value === null || typeof value !== "object") return null;
  const name = value.constructor?.name;
  const known = [
    "DeleteTransform",
    "ServerTimestampTransform",
    "ArrayUnionTransform",
    "ArrayRemoveTransform",
    "NumericIncrementTransform",
  ];
  if (name && known.includes(name)) return name;
  if (value instanceof FieldValue) {
    throw new Error(
      `fake-firestore: unrecognised FieldValue sentinel ${String(name)} — teach the fake about it rather than storing it`,
    );
  }
  return null;
}

function elementsOf(value: unknown): unknown[] {
  return (value as { elements?: unknown[] }).elements ?? [];
}

function getAt(doc: FakeDoc, segments: string[]): unknown {
  let cursor: unknown = doc;
  for (const segment of segments) {
    if (cursor === null || typeof cursor !== "object") return undefined;
    cursor = (cursor as FakeDoc)[segment];
  }
  return cursor;
}

function setAt(doc: FakeDoc, segments: string[], value: unknown): void {
  let cursor: FakeDoc = doc;
  for (const segment of segments.slice(0, -1)) {
    const next = cursor[segment];
    if (next === null || typeof next !== "object" || Array.isArray(next)) {
      cursor[segment] = {};
    }
    cursor = cursor[segment] as FakeDoc;
  }
  cursor[segments[segments.length - 1]] = value;
}

function deleteAt(doc: FakeDoc, segments: string[]): void {
  let cursor: unknown = doc;
  for (const segment of segments.slice(0, -1)) {
    if (cursor === null || typeof cursor !== "object") return;
    cursor = (cursor as FakeDoc)[segment];
  }
  if (cursor !== null && typeof cursor === "object") {
    delete (cursor as FakeDoc)[segments[segments.length - 1]];
  }
}

interface Filter {
  field: string;
  op: string;
  value: unknown;
}

const DOCUMENT_ID = "__name__";

/**
 * Segment by segment, each compared as UTF-8 bytes, which is how Firestore
 * orders document paths; a whole-string compare would sort `a/b` against
 * `a-c/d` on the separator.
 */
function comparePaths(a: string, b: string): number {
  const x = a.split("/");
  const y = b.split("/");
  for (let i = 0; i < Math.min(x.length, y.length); i++) {
    const c = Buffer.compare(Buffer.from(x[i], "utf8"), Buffer.from(y[i], "utf8"));
    if (c !== 0) return c;
  }
  return x.length - y.length;
}

function matchesDocumentId(path: string, filter: Filter): boolean {
  const bound = (filter.value as { path?: unknown } | null)?.path;
  if (typeof bound !== "string") {
    throw new Error("fake-firestore: a documentId() bound must be a document reference");
  }
  switch (filter.op) {
    case ">=":
      return comparePaths(path, bound) >= 0;
    case "<":
      return comparePaths(path, bound) < 0;
    default:
      throw new Error(
        `fake-firestore: documentId() operator ${filter.op} is not modelled — teach the fake about it`,
      );
  }
}

/**
 * The two operators these suites need. Anything else throws rather than
 * silently matching everything — a query the fake does not understand would
 * make an assertion pass for the wrong reason.
 */
function matches(stored: unknown, filter: Filter): boolean {
  switch (filter.op) {
    case "==":
      return stored === filter.value;
    case "array-contains":
      return Array.isArray(stored) && stored.includes(filter.value);
    case "<":
      // Strings only: an inequality never matches a value of another type.
      if (typeof filter.value !== "string") break;
      return typeof stored === "string" && stored < filter.value;
    default:
      break;
  }
  throw new Error(
    `fake-firestore: operator ${filter.op} is not modelled — teach the fake about it`,
  );
}

export class FakeFirestore {
  /** Live document store, keyed by full path. */
  readonly docs = new Map<string, FakeDoc>();
  /** Every APPLIED write, in order. Seeding is not recorded. */
  readonly writes: FakeWrite[] = [];
  private autoId = 0;
  private readonly options: FakeFirestoreOptions;
  private readonly now: Timestamp;

  constructor(options: FakeFirestoreOptions = {}) {
    this.options = options;
    this.now = options.now ?? Timestamp.fromMillis(1_700_000_000_000);
  }

  private refuseUpdate(path: string): void {
    if (!this.options.failUpdateAt?.(path)) return;
    throw Object.assign(new Error(`fake-firestore: update refused at ${path}`), {
      code: 13,
    });
  }

  /** The SUT-facing handle. */
  get db(): Firestore {
    return this as unknown as Firestore;
  }

  /** Puts a document in place without recording a write. */
  seed(path: string, data: FakeDoc): void {
    this.docs.set(path, clone(data) as FakeDoc);
  }

  /** Current stored state of a document, or undefined. */
  read(path: string): FakeDoc | undefined {
    const doc = this.docs.get(path);
    return doc === undefined ? undefined : (clone(doc) as FakeDoc);
  }

  has(path: string): boolean {
    return this.docs.has(path);
  }

  /** Paths of the direct children of a collection path. */
  childPaths(collectionPath: string): string[] {
    const prefix = `${collectionPath}/`;
    return [...this.docs.keys()]
      .filter(
        (path) => path.startsWith(prefix) && !path.slice(prefix.length).includes("/"),
      )
      .sort();
  }

  // --- the Firestore surface the SUTs use --------------------

  collection(path: string): FakeColRef {
    return this.colRef(path);
  }

  doc(path: string): FakeDocRef {
    return this.docRef(path);
  }

  /**
   * Accepts a trailing `{ fieldMask }` the way the Admin SDK's `ReadOptions`
   * does, and projects on it; without this the options object would be read
   * as a document reference.
   */
  async getAll(
    ...args: Array<FakeDocRef | { fieldMask?: string[] }>
  ): Promise<FakeDocSnap[]> {
    const last = args[args.length - 1];
    const options =
      last !== undefined && !("path" in last)
        ? (args.pop() as { fieldMask?: string[] })
        : undefined;
    const fields = options?.fieldMask ?? null;
    return (args as FakeDocRef[]).map((ref) =>
      this.snapshot(ref.path, fields),
    );
  }

  async runTransaction<T>(fn: (tx: unknown) => Promise<T>): Promise<T> {
    const attempts = Math.max(1, this.options.retryTransactions ?? 1);
    let pending: Pending[] = [];
    let result!: T;
    for (let attempt = 1; attempt <= attempts; attempt++) {
      // A retried run starts with an empty buffer: the conflicted run's writes
      // never landed.
      const buffer: Pending[] = [];
      pending = buffer;
      const tx = {
        // A query as well as a document, as the real `Transaction.get` takes.
        get: async (ref: FakeDocRef | FakeQuery) =>
          "where" in ref ? ref.get() : this.snapshot(ref.path),
        set: (ref: FakeDocRef, data: FakeDoc, options?: unknown) => {
          if (isFlatMerge(options, data)) {
            buffer.push({ op: "merge", path: ref.path, data });
            return;
          }
          rejectSetOptions(options);
          buffer.push({ op: "set", path: ref.path, data });
        },
        update: (ref: FakeDocRef, data: FakeDoc) =>
          void buffer.push({ op: "update", path: ref.path, data }),
        delete: (ref: FakeDocRef) =>
          void buffer.push({ op: "delete", path: ref.path }),
      };
      result = await fn(tx);
      if (attempt < attempts) this.options.onTransactionAttempt?.(attempt, this);
    }
    // Existence is checked for the WHOLE batch first: a real commit that hits a
    // missing update target applies none of its writes, and the "nothing was
    // written" assertions would be wrong if this applied a prefix of them.
    for (const write of pending) {
      if (write.op === "update" && !this.docs.has(write.path)) {
        throw notFound(write.path);
      }
      if (write.op === "update") this.refuseUpdate(write.path);
    }
    for (const write of pending) this.apply(write);
    return result;
  }

  batch(): never {
    throw new Error("fake-firestore: batch() is not modelled — add it if a SUT starts using it");
  }

  collectionGroup(name: string): FakeQuery {
    return this.query(() =>
      [...this.docs.keys()]
        .filter((path) => {
          const segments = path.split("/");
          return segments.length >= 2 && segments[segments.length - 2] === name;
        })
        .sort(),
    );
  }

  // --- internals -------------------------------------------------------------

  private snapshot(path: string, fields: string[] | null = null): FakeDocSnap {
    const stored = this.docs.get(path);
    const ref = this.docRef(path);
    // `select(...f)` PROJECTS: only `f` survives, and the field-less form
    // leaves `{}`. Anything unselected reads back `undefined`, exactly as it
    // would from a real projected snapshot.
    const project = (doc: FakeDoc): FakeDoc => {
      if (fields === null) return doc;
      const out: FakeDoc = {};
      for (const f of fields) {
        const v = getAt(doc, f.split("."));
        if (v !== undefined) out[f] = v;
      }
      return out;
    };
    const visible = (field: string): boolean =>
      fields === null || fields.includes(field);
    return {
      id: ref.id,
      exists: stored !== undefined,
      ref,
      data: () =>
        stored === undefined ? undefined : (project(clone(stored) as FakeDoc)),
      get: (field: string) =>
        stored === undefined || !visible(field)
          ? undefined
          : clone(getAt(stored, field.split("."))),
    };
  }

  private docRef(path: string): FakeDocRef {
    // eslint-disable-next-line @typescript-eslint/no-this-alias
    const self = this;
    const segments = path.split("/");
    const collectionSegments = segments.slice(0, -1);
    return {
      id: segments[segments.length - 1],
      path,
      get parent() {
        return {
          id: collectionSegments[collectionSegments.length - 1],
          path: collectionSegments.join("/"),
          parent:
            collectionSegments.length > 1
              ? self.docRef(collectionSegments.slice(0, -1).join("/"))
              : null,
        };
      },
      collection: (name: string) => this.colRef(`${path}/${name}`),
      get: async () => this.snapshot(path),
      set: async (data: FakeDoc, options?: unknown) => {
        rejectSetOptions(options);
        return this.apply({ op: "set", path, data });
      },
      update: async (data: FakeDoc) => {
        this.refuseUpdate(path);
        this.apply({ op: "update", path, data });
      },
      delete: async () => {
        if (this.options.failDeleteAt?.(path)) {
          throw Object.assign(new Error(`fake-firestore: delete refused at ${path}`), {
            code: 13,
          });
        }
        this.apply({ op: "delete", path });
      },
    };
  }

  private colRef(path: string): FakeColRef {
    return {
      path,
      doc: (id?: string) => this.docRef(`${path}/${id ?? `auto-${++this.autoId}`}`),
      add: async (data: FakeDoc) => {
        if (this.options.failAdds) {
          throw Object.assign(new Error("fake-firestore: add refused"), { code: 13 });
        }
        const ref = this.docRef(`${path}/auto-${++this.autoId}`);
        this.apply({ op: "set", path: ref.path, data });
        return ref;
      },
      listDocuments: async () => {
        const prefix = `${path}/`;
        const ids = new Set<string>();
        for (const p of this.docs.keys()) {
          if (p.startsWith(prefix)) ids.add(p.slice(prefix.length).split("/")[0]);
        }
        return [...ids].sort().map((id) => this.docRef(`${path}/${id}`));
      },
      ...this.query(() => this.childPaths(path)),
    };
  }

  /** Deletes every document at or below [ref]'s path, each as a recorded write. */
  async recursiveDelete(ref: { path: string }): Promise<void> {
    const prefix = `${ref.path}/`;
    for (const p of [...this.docs.keys()].sort()) {
      if (p === ref.path || p.startsWith(prefix)) this.apply({ op: "delete", path: p });
    }
  }

  /** A query over the paths `candidates` yields, filtered and limited. */
  private query(candidates: () => string[]): FakeQuery {
    const query = (
      limit: number | null,
      filters: Filter[],
      fields: string[] | null = null,
      page: { desc: boolean; after: string | null } = { desc: false, after: null },
    ): FakeQuery => ({
      limit: (n: number) => query(n, filters, fields, page),
      orderBy: (field: string | FieldPath, direction = "asc") => {
        if (typeof field === "string" || !field.isEqual(FieldPath.documentId())) {
          throw new Error("fake-firestore: orderBy is modelled for documentId() only");
        }
        return query(limit, filters, fields, { ...page, desc: direction === "desc" });
      },
      startAfter: (snap: { ref: { path: string } }) =>
        query(limit, filters, fields, { ...page, after: snap.ref.path }),
      select: (...f: string[]) => {
        // Dotted paths would answer wrong QUIETLY in both directions: a flat
        // `"a.b"` key where the real thing nests, and `get("a.b")` reading
        // undefined after `select("a")`. Throwing keeps this file's contract —
        // unmodelled means loud, never a wrong answer.
        for (const name of f) {
          if (name.includes(".")) {
            throw new Error(
              `fake-firestore: select("${name}") — dotted field paths are not modelled`,
            );
          }
        }
        return query(limit, filters, f, page);
      },
      where: (field: string | FieldPath, op: string, value: unknown) => {
        let name: string;
        if (typeof field === "string") {
          name = field;
        } else if (field.isEqual(FieldPath.documentId())) {
          name = DOCUMENT_ID;
        } else {
          throw new Error("fake-firestore: a FieldPath other than documentId() is not modelled");
        }
        return query(limit, [...filters, { field: name, op, value }], fields, page);
      },
      get: async () => {
        const after = page.after;
        const ordered = page.desc ? [...candidates()].reverse() : candidates();
        const matching = ordered.filter((p) => {
          if (after !== null && (page.desc ? p >= after : p <= after)) return false;
          const stored = this.docs.get(p);
          return (
            stored !== undefined &&
            filters.every((f) =>
              f.field === DOCUMENT_ID
                ? matchesDocumentId(p, f)
                : matches(getAt(stored, f.field.split(".")), f),
            )
          );
        });
        const rows = (limit === null ? matching : matching.slice(0, limit)).map(
          (p) => this.snapshot(p, fields),
        );
        return { size: rows.length, empty: rows.length === 0, docs: rows };
      },
    });
    return query(null, []);
  }

  private apply(write: Pending): void {
    if (write.op === "delete") {
      this.docs.delete(write.path);
    } else if (write.op === "merge") {
      const current = this.docs.get(write.path) ?? {};
      this.applyUpdate(current, write.data ?? {});
      this.docs.set(write.path, current);
    } else if (write.op === "set") {
      this.docs.set(write.path, this.resolveForSet(write.data ?? {}));
    } else {
      const current = this.docs.get(write.path);
      if (current === undefined) throw notFound(write.path);
      this.applyUpdate(current, write.data ?? {});
    }
    this.writes.push({ op: write.op, path: write.path, data: write.data });
  }

  /** `set()` accepts data plus `serverTimestamp()`; anything else is a bug. */
  private resolveForSet(data: FakeDoc): FakeDoc {
    const resolve = (value: unknown): unknown => {
      const kind = transformKind(value);
      if (kind === "ServerTimestampTransform") return this.now;
      if (kind !== null) {
        throw new Error(
          `fake-firestore: ${kind} is not valid inside a set() without merge`,
        );
      }
      if (Array.isArray(value)) return value.map(resolve);
      if (
        value !== null &&
        typeof value === "object" &&
        (value.constructor === Object || value.constructor === undefined)
      ) {
        const out: FakeDoc = {};
        for (const [k, v] of Object.entries(value as FakeDoc)) out[k] = resolve(v);
        return out;
      }
      return value;
    };
    return resolve(data) as FakeDoc;
  }

  private applyUpdate(doc: FakeDoc, data: FakeDoc): void {
    for (const [key, value] of Object.entries(data)) {
      // A dotted key addresses ONE literal path — which is the whole reason the
      // production code refuses a uid containing a dot.
      const segments = key.split(".");
      const kind = transformKind(value);
      if (kind === "DeleteTransform") {
        deleteAt(doc, segments);
        continue;
      }
      if (kind === "ServerTimestampTransform") {
        setAt(doc, segments, this.now);
        continue;
      }
      if (kind === "NumericIncrementTransform") {
        const current = getAt(doc, segments);
        const operand = (value as { operand?: unknown }).operand;
        if (typeof operand !== "number") {
          throw new Error("fake-firestore: increment without a numeric operand");
        }
        setAt(doc, segments, (typeof current === "number" ? current : 0) + operand);
        continue;
      }
      if (kind === "ArrayUnionTransform" || kind === "ArrayRemoveTransform") {
        const current = getAt(doc, segments);
        const base = Array.isArray(current) ? [...current] : [];
        const elements = elementsOf(value);
        for (const element of elements) {
          if (element !== null && typeof element === "object") {
            throw new Error(
              "fake-firestore: array transforms are modelled for primitives only",
            );
          }
        }
        setAt(
          doc,
          segments,
          kind === "ArrayUnionTransform"
            ? [...base, ...elements.filter((e) => !base.includes(e))]
            : base.filter((e) => !elements.includes(e)),
        );
        continue;
      }
      setAt(doc, segments, clone(value));
    }
  }
}
