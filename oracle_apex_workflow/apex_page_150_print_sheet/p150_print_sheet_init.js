/* ============================================================================
   Page 150 - Official Printable Approval Sheet (Page Load Initialization)
   Paste into: Page 150 -> JavaScript -> Execute when Page Loads
   Requires:   p150_print_sheet_global.js loaded in File URLs OR
               Function and Global Variable Declaration.
   ============================================================================ */

DFPrintSheetPage.init({
  callbacks: {
    loadVersion: "LOAD_VERSION"
  }
});
