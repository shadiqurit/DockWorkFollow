/* ============================================================================
   Page 111 - Workflow Steps and Conditions Studio (Page Load Initialization)
   Paste into: Page 111 -> JavaScript -> Execute when Page Loads
   ============================================================================ */

DFWorkflowStepsPage.init({
  callbacks: {
    get: "GET_WORKFLOW_STEPS",
    save: "SAVE_WORKFLOW_STEPS",
    searchEmp: "SEARCH_EMPLOYEES"
  }
});
