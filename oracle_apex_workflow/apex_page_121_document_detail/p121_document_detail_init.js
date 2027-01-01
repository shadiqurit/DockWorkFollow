/* ============================================================================
   Page 121 - Document Detail & Approval Action Bar (Page Load Initialization)
   Paste into: Page 121 -> JavaScript -> Execute when Page Loads
   Requires:   p121_document_detail_global.js loaded in File URLs OR
               Function and Global Variable Declaration.
   ============================================================================ */

DFDocumentDetailPage.init({
  callbacks: {
    getDetail: "GET_DETAIL",
    workflowAction: "WORKFLOW_ACTION",
    returnDocument: "RETURN_DOCUMENT",
    requestReview: "REQUEST_REVIEW",
    completeReview: "COMPLETE_REVIEW",
    distributeDocument: "DISTRIBUTE_DOCUMENT",
    acknowledgeDistribution: "ACKNOWLEDGE_DISTRIBUTION",
    searchEmployees: "SEARCH_EMPLOYEES",
    downloadAttachment: "DOWNLOAD_ATTACHMENT"
  }
});
