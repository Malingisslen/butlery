part of 'veckomeny_view.dart';

extension _VeckomenyScaffold on _VeckomenyViewContentState {
  Widget _buildScaffold(
    BuildContext context,
    MenuViewModel viewModel,
    WeeklyMenuPlanViewModel planVm,
  ) {
    // Watched: the household learns the week is its own after this builds.
    final household = context.watch<HouseholdWeekViewModel?>();
    final teen = household?.isTeen ?? false;
    final ownWeekWithDishes =
        widget.realtimeMenuId == null &&
        planVm.hasEntries &&
        !planVm.selectionMode;
    final page = ButleryPage.rot(
      onInk: true,
      title: wishOpen ? context.l10n.menuPromptQuestion : context.l10n.menuWeek,
      secondaryLine: wishOpen ? null : weekLineFor(context, planVm),
      actions: wishOpen
          ? [wishCancelButton(context)]
          : buildVeckomenyRootActions(
              context,
              viewModel: viewModel,
              isLiveMenu: widget.realtimeMenuId != null,
              onSave: () => unawaited(
                VeckomenyDialogs.showSaveMenuDialog(
                  context,
                  viewModel: viewModel,
                  availableFriends: _friendsService.friends,
                  weekEntries: ownWeekWithDishes
                      ? weekEntriesForShare(
                          planVm.plan,
                          viewModel,
                          placedSignature: _placedSignature,
                        )
                      : const [],
                ),
              ),
              onClear: _clearMenu,
              canSaveWeek: ownWeekWithDishes && !teen,
              onSaveWeek: () => showSaveWeekTemplateDialog(context, planVm),
              canShareImage: ownWeekWithDishes,
              readOnly: teen,
              onShareImage: () =>
                  unawaited(showVeckomenyShareImageSheet(context, planVm)),
              planViewModel: planVm,
              weekEditable: widget.realtimeMenuId == null && !teen,
              onOpenTrip: planVm.tripHouseholdId != null
                  ? () => unawaited(showTripSheet(context, planVm))
                  : null,
            ),
      width: PageWidth.wide,
      body: VeckomenyBody(
        viewModel: viewModel,
        viewMode: _viewMode,
        realtimeMenuId: widget.realtimeMenuId,
        promptController: _promptController,
        promptFocusNode: _promptFocusNode,
        revealing: _revealing,
        draftCard: buildDraftCard(context, viewModel),
        onSetViewMode: _selectViewMode,
        onGenerate: ({pantryFocus}) => runWeekAction(
          _weekState(planVm) == WeekFillState.partial
              ? WeekAction.fillRest
              : WeekAction.suggest,
          pantryFocus: pantryFocus,
        ),
        weekState: _weekState(planVm),
        openDinners: openDinnersFor(planVm, wishesVm),
        onReplan: () => unawaited(runWeekAction(WeekAction.replan)),
        onCancelPlanning: cancelPlanning,
        onPromptChanged: _refreshPrompt,
        activeWishSourceId: _activeFill?.sourceId,
        onPickWish: pickWish,
        wishes: wishesVm,
        onOpenAllWishes: () => unawaited(openWishesSheet()),
        onOpenSavedWeeks: () => unawaited(_openSavedWeeks()),
        wishTopKey: wishTopKey,
        weekKey: weekKey,
        wishOpen: wishOpen,
        onWishClose: closeWish,
        weekEditKey: weekEditKey,
        readAs: wishReadAsRow(),
        onReplanInstead: () => unawaited(
          runWeekAction(
            _weekState(planVm) == WeekFillState.partial
                ? WeekAction.fillRest
                : WeekAction.replan,
          ),
        ),
        onRevealDone: _finishReveal,
      ),
      // BUT-2275: the footer is the Scaffold's bottom slot, so the shopping
      // button never covers "Jag placerar själv".
      bottomNavigationBar: _buildFooter(context, viewModel),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: wishOpen
          ? wishButton(context, _weekState(planVm), viewModel.isGenerating)
          : null,
    );
    // Back closes the opened box before it leaves the page.
    return PopScope(
      canPop: !wishOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) closeWish();
      },
      child: VeckomenySnackBarInset(child: page),
    );
  }
}
