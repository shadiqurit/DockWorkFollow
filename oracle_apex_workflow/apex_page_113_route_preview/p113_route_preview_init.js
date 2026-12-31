/* ============================================================================
   Page 113 - Route Preview and Live Simulator (Page Load Initialization)
   Paste into: Page 113 -> JavaScript -> Execute when Page Loads
   ============================================================================ */

DFRoutePreviewPage.init({
  callbacks: {
    simulate: "SIMULATE_ROUTE",
    searchEmp: "SEARCH_EMPLOYEES"
  }
});
