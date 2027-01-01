/* ============================================================================
   Page 133 - Document List & Live Tracking Studio (Page Load Initialization)
   Paste into: Page 133 -> JavaScript -> Execute when Page Loads
   Requires:   p133_document_tracking_global.js loaded in File URLs OR
               Function and Global Variable Declaration.
   ============================================================================ */

DFDocumentTrackingPage.init({
  defaultScope: "MY_DOCS",
  callbacks: {
    listTracking: "LIST_TRACKING",
    getDocumentTracking: "GET_DOCUMENT_TRACKING"
  }
});
