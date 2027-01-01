/* ============================================================================
   Page 130 - My Work Inbox (Page Load Initialization)
   Paste into: Page 130 -> JavaScript -> Execute when Page Loads
   Requires:   p130_my_inbox_global.js loaded in File URLs OR
               Function and Global Variable Declaration.
   ============================================================================ */

DFMyInboxPage.init({
  defaultTab: "approvals",
  callbacks: {
    refreshInbox: "REFRESH_INBOX",
    completeReview: "COMPLETE_REVIEW",
    markViewed: "MARK_VIEWED",
    acknowledgeReceived: "ACKNOWLEDGE_RECEIVED"
  }
});
