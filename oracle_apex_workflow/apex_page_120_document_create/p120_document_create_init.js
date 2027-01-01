/* ============================================================================
   Page 120 - Create / Edit Document Studio (Page Load Initialization)
   Paste into: Page 120 -> JavaScript -> Execute when Page Loads
   Requires:   p120_document_create_global.js loaded in File URLs OR
               Function and Global Variable Declaration.
   ============================================================================ */

DFDocumentCreatePage.init({
  callbacks: {
    loadDocument: "LOAD_DOCUMENT",
    listMyDrafts: "LIST_MY_DRAFTS",
    saveDocument: "SAVE_DOCUMENT",
    submitDocument: "SUBMIT_DOCUMENT",
    previewRoute: "PREVIEW_ROUTE",
    stageAttachment: "STAGE_ATTACHMENT",
    removeStagedAttachment: "REMOVE_STAGED_ATTACHMENT",
    deleteCommittedAttachment: "DELETE_COMMITTED_ATTACHMENT",
    cancelDocument: "CANCEL_DOCUMENT",
    deleteDraft: "DELETE_DRAFT"
  }
});
