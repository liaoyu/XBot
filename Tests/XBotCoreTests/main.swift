import Foundation

let tests: [(String, () throws -> Void)] = [
    ("ChatLogic.collapseKeepsUserMessages", ChatLogicTests.collapseKeepsUserMessages),
    ("ChatLogic.collapseFoldsToolStepsThenKeepsAnswer", ChatLogicTests.collapseFoldsToolStepsThenKeepsAnswer),
    ("ChatLogic.collapsePromotesLastThoughtWhenNoAnswer", ChatLogicTests.collapsePromotesLastThoughtWhenNoAnswer),
    ("ChatLogic.visibleMessagesAppendsDraftWhileSending", ChatLogicTests.visibleMessagesAppendsDraftWhileSending),
    ("ChatLogic.visibleMessagesKeepsStreamingDraftOutOfHistoryFold", ChatLogicTests.visibleMessagesKeepsStreamingDraftOutOfHistoryFold),
    ("ChatLogic.eventSessionFieldsReadNestedPayloads", ChatLogicTests.eventSessionFieldsReadNestedPayloads),
    ("ChatLogic.renamingUpdatesMatchingSessionTitle", ChatLogicTests.renamingUpdatesMatchingSessionTitle),
    ("ChatLogic.placeholderTitlesAreNotShown", ChatLogicTests.placeholderTitlesAreNotShown),
    ("ChatLogic.adoptingTitleOnlyFillsPlaceholders", ChatLogicTests.adoptingTitleOnlyFillsPlaceholders),
    ("ChatLogic.mergingTitlesKeepsBetterLocalName", ChatLogicTests.mergingTitlesKeepsBetterLocalName),
    ("ChatLogic.sessionBelongsComparesResolvedPaths", ChatLogicTests.sessionBelongsComparesResolvedPaths),
    ("ChatLogic.latestSessionPrefersMatchingDirectory", ChatLogicTests.latestSessionPrefersMatchingDirectory),
    ("ChatLogic.latestSessionFallsBackWhenNoDirectories", ChatLogicTests.latestSessionFallsBackWhenNoDirectories),
    ("ChatLogic.sessionsKeepsMatchingDirectoryEntries", ChatLogicTests.sessionsKeepsMatchingDirectoryEntries),
    ("ChatLogic.sessionsKeepsKnownIDsAfterMove", ChatLogicTests.sessionsKeepsKnownIDsAfterMove),
    ("ChatLogic.latestSessionPrefersKnownIDOverDirectoryOrder", ChatLogicTests.latestSessionPrefersKnownIDOverDirectoryOrder),
    ("ChatLogic.latestSessionSkipsKnownIDsMissingFromList", ChatLogicTests.latestSessionSkipsKnownIDsMissingFromList),
    ("ChatLogic.clipPreviewCollapsesWhitespace", ChatLogicTests.clipPreviewCollapsesWhitespace),
    ("ChatLogic.plainTextPrefersAssistantAnswer", ChatLogicTests.plainTextPrefersAssistantAnswer),
    ("ChatLogic.collapseStopsAtCompactedDivider", ChatLogicTests.collapseStopsAtCompactedDivider),
    ("ChatLogic.looksInFlightWhenLastAssistantStillRunning", ChatLogicTests.looksInFlightWhenLastAssistantStillRunning),
    ("ChatLogic.resumeSendingMovesInFlightAssistantIntoDraft", ChatLogicTests.resumeSendingMovesInFlightAssistantIntoDraft),
    ("ChatLogic.resumeSendingFoldsCurrentTurnIntoOneDraft", ChatLogicTests.resumeSendingFoldsCurrentTurnIntoOneDraft),
    ("ChatLogic.resumeSendingFoldsCompletedTurnInsteadOfExtraWorking", ChatLogicTests.resumeSendingFoldsCompletedTurnInsteadOfExtraWorking),
    ("ChatLogic.resumeSendingShowsWorkingWhenTurnStillOpen", ChatLogicTests.resumeSendingShowsWorkingWhenTurnStillOpen),
    ("ChatLogic.executionFailedOnlyWhenEveryStepFailed", ChatLogicTests.executionFailedOnlyWhenEveryStepFailed),
    ("ChatLogic.previewTextFallsBackToAttachmentName", ChatLogicTests.previewTextFallsBackToAttachmentName),
    ("ChatLogic.lastPreviewUsesNewestMessage", ChatLogicTests.lastPreviewUsesNewestMessage),
    ("ChatLogic.recentTimeLabelMatchesWeChatStyle", ChatLogicTests.recentTimeLabelMatchesWeChatStyle),
    ("ChatLogic.collapseHidesQuestionTools", ChatLogicTests.collapseHidesQuestionTools),
    ("ChatLogic.visibleMessagesHidesQuestionDraftWhileWaiting", ChatLogicTests.visibleMessagesHidesQuestionDraftWhileWaiting),
    ("ChatLogic.sidebarPreviewPrefersPendingForm", ChatLogicTests.sidebarPreviewPrefersPendingForm),
    ("ChatLogic.contentRevisionIgnoresComposer", ChatLogicTests.contentRevisionIgnoresComposer),
    ("ChatLogic.contentRevisionTracksDraftAndToolOutputLength", ChatLogicTests.contentRevisionTracksDraftAndToolOutputLength),
    ("Linkify.detectsBareHTTPSLinks", LinkifyTests.detectsBareHTTPSLinks),
    ("Linkify.detectsLinkInsideSurroundingText", LinkifyTests.detectsLinkInsideSurroundingText),
    ("Linkify.applyAddsLinkAttribute", LinkifyTests.applyAddsLinkAttribute),
    ("Linkify.applyKeepsExistingMarkdownLink", LinkifyTests.applyKeepsExistingMarkdownLink),
    ("Linkify.applyDoesNotOverwriteExistingURL", LinkifyTests.applyDoesNotOverwriteExistingURL),
    ("Linkify.skipsEmptyAndNonLinks", LinkifyTests.skipsEmptyAndNonLinks),
    ("TaskNotice.skipsAlertWhenWatchingFocusedSession", TaskNoticeTests.skipsAlertWhenWatchingFocusedSession),
    ("TaskNotice.bodyPrefersPreviewThenSessionTitle", TaskNoticeTests.bodyPrefersPreviewThenSessionTitle),
    ("FormParsing.parsesNestedFormCreatedPayload", FormParsingTests.parsesNestedFormCreatedPayload),
    ("FormParsing.choiceAnswerUsesOptionValue", FormParsingTests.choiceAnswerUsesOptionValue),
    ("FormParsing.customAnswerSendsTypedText", FormParsingTests.customAnswerSendsTypedText),
    ("FormParsing.multiselectAnswerJoinsCustomText", FormParsingTests.multiselectAnswerJoinsCustomText),
    ("FormParsing.booleanAnswerSendsTrueFalse", FormParsingTests.booleanAnswerSendsTrueFalse),
    ("FormParsing.initialDraftUsesMatchingDefault", FormParsingTests.initialDraftUsesMatchingDefault),
    ("MessageParsing.parsesUserMessageFromCodable", MessageParsingTests.parsesUserMessageFromCodable),
    ("MessageParsing.parsesUserFilesFromCodable", MessageParsingTests.parsesUserFilesFromCodable),
    ("MessageParsing.parsesUserFilesFromDictionary", MessageParsingTests.parsesUserFilesFromDictionary),
    ("MessageParsing.prefersEmbeddedFileDataOverLocalURI", MessageParsingTests.prefersEmbeddedFileDataOverLocalURI),
    ("MessageParsing.parsesAssistantToolsAndText", MessageParsingTests.parsesAssistantToolsAndText),
    ("MessageParsing.decodesMessageListJSON", MessageParsingTests.decodesMessageListJSON),
    ("MessageParsing.marksAssistantIncompleteWhenToolStillRunning", MessageParsingTests.marksAssistantIncompleteWhenToolStillRunning),
    ("MessageParsing.skipsEmptyAssistantAndUnknownTypes", MessageParsingTests.skipsEmptyAssistantAndUnknownTypes),
    ("MessageParsing.parsesCompactionMessage", MessageParsingTests.parsesCompactionMessage),
    ("MessageParsing.parsesCompactionPartOnAssistant", MessageParsingTests.parsesCompactionPartOnAssistant),
    ("MessageParsing.compactionOnlyAssistantBecomesDivider", MessageParsingTests.compactionOnlyAssistantBecomesDivider),
    ("MessageParsing.decodesNestedInfoPartsCompaction", MessageParsingTests.decodesNestedInfoPartsCompaction),
    ("MessageParsing.modelParsingFiltersDisabledAndDeprecated", MessageParsingTests.modelParsingFiltersDisabledAndDeprecated),
    ("MessageParsing.toolDetailPrefersInputOverTitle", MessageParsingTests.toolDetailPrefersInputOverTitle),
    ("MessageParsing.toolItemKeepsFullInputAndOutput", MessageParsingTests.toolItemKeepsFullInputAndOutput),
    ("MessageParsing.parsesMessagePageCursor", MessageParsingTests.parsesMessagePageCursor),
    ("MessageParsing.mergesUniqueNewestFirstPages", MessageParsingTests.mergesUniqueNewestFirstPages),
    ("MessageParsing.nestedInfoRowsKeepCursorAndID", MessageParsingTests.nestedInfoRowsKeepCursorAndID),
    ("Markdown.parsesGFMTableWithIntro", MarkdownTests.parsesGFMTableWithIntro),
    ("Markdown.parsesFencedCodeAndList", MarkdownTests.parsesFencedCodeAndList),
    ("Markdown.joinsListItemsSeparatedByBlankLines", MarkdownTests.joinsListItemsSeparatedByBlankLines),
    ("Markdown.keepsOrderedNumbersWithNestedLists", MarkdownTests.keepsOrderedNumbersWithNestedLists),
    ("Markdown.ignoresIncompleteTableWithoutSeparator", MarkdownTests.ignoresIncompleteTableWithoutSeparator),
    ("Markdown.plainTextKeepsHashLinks", MarkdownTests.plainTextKeepsHashLinks),
    ("Markdown.parsesLongThematicBreaks", MarkdownTests.parsesLongThematicBreaks),
    ("Markdown.dropsTrailingEmptyTableColumns", MarkdownTests.dropsTrailingEmptyTableColumns),
    ("Markdown.highlightMarksKeywordsStringsAndComments", MarkdownTests.highlightMarksKeywordsStringsAndComments),
    ("Markdown.numericTableValueKeepsCountsAndRejectsLongIDs", MarkdownTests.numericTableValueKeepsCountsAndRejectsLongIDs),
    ("Markdown.parsesPlusAndTaskLists", MarkdownTests.parsesPlusAndTaskLists),
    ("Markdown.keepsOrderedStartNumbers", MarkdownTests.keepsOrderedStartNumbers),
    ("Markdown.fenceLanguageTakesFirstToken", MarkdownTests.fenceLanguageTakesFirstToken),
    ("Markdown.parsesTableAlignments", MarkdownTests.parsesTableAlignments),
    ("Markdown.plainTextKeepsSnakeCase", MarkdownTests.plainTextKeepsSnakeCase),
    ("Markdown.quoteKeepsInnerList", MarkdownTests.quoteKeepsInnerList),
]

var failed = 0
for (name, test) in tests {
    do {
        try test()
        print("ok  \(name)")
    } catch {
        failed += 1
        print("FAIL \(name): \(error)")
    }
}
if failed > 0 {
    fputs("\(failed) failed\n", stderr)
    exit(1)
}
print("\(tests.count) passed")
