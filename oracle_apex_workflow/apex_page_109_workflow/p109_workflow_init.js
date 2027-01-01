/* ============================================================================
   Page 109 - Workflow Master Studio (Page Load Initialization)
   Paste into: Page 109 -> JavaScript -> Execute when Page Loads
   Requires:   p109_workflow_global.js loaded in File URLs OR
               Function and Global Variable Declaration.
   ============================================================================ */

DFWorkflowPage.init({
  defaultView: "cards",
  defaultActiveOnCreate: false,
  callbacks: {
    list: "LIST_WORKFLOWS",
    get: "GET_WORKFLOW",
    save: "SAVE_WORKFLOW",
    toggle: "TOGGLE_WORKFLOW_ACTIVE",
    newVersion: "CREATE_NEW_VERSION",
    deleteWorkflow: "DELETE_WORKFLOW"
  }
});
