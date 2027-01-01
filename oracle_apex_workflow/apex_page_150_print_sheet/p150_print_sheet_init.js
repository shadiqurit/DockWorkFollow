/* ============================================================================
   Page 150 - Official Printable Document & Approval Sheet (Page Load Init)
   Paste into: Page 150 -> JavaScript -> Execute when Page Loads
   Requires:   p150_print_sheet_global.js loaded in File URLs OR
               Function and Global Variable Declaration.
   Tip:        Upload your company logo to Shared Components -> Static
               Application Files (e.g. company_logo.png) and set logoUrl below.
   ============================================================================ */

DFPrintSheetPage.init({
  logoUrl: "",             // e.g. "#APP_FILES#company_logo.png"
  defaultStyle: "modern",  // "modern" (Clean Executive) or "classic" (Traditional Serif)
  callbacks: {
    loadVersion: "LOAD_VERSION"
  }
});
