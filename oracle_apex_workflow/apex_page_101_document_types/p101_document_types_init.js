/* ============================================================================
   Page 101 - Document Types & Number Formats Studio (Page Load Initialization)
   Paste into: Page 101 -> JavaScript -> Execute when Page Loads
   Requires:   p101_document_types_global.js loaded in File URLs OR
               Function and Global Variable Declaration.
   ============================================================================ */

DFDocumentTypesPage.init({
  defaultTab: "studio",
  callbacks: {
    list: "LIST_DOC_TYPES",
    saveType: "SAVE_DOC_TYPE",
    toggleType: "TOGGLE_DOC_TYPE_ACTIVE",
    deleteType: "DELETE_DOC_TYPE",
    saveFormat: "SAVE_NUMBER_FORMAT",
    toggleFormat: "TOGGLE_NUMBER_FORMAT_ACTIVE",
    deleteFormat: "DELETE_NUMBER_FORMAT",
    provisionDefault: "PROVISION_DEFAULT_FORMAT"
  }
});
