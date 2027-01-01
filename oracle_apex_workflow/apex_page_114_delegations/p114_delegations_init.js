/* ============================================================================
   Page 114 - Delegations Setup Studio (Page Load Initialization)
   Paste into: Page 114 -> JavaScript -> Execute when Page Loads
   Requires:   p114_delegations_global.js loaded in File URLs OR
               Function and Global Variable Declaration.
   ============================================================================ */

DFDelegationsPage.init({
  callbacks: {
    list: "LIST_DELEGATIONS",
    save: "SAVE_DELEGATION",
    toggleActive: "TOGGLE_DELEGATION_ACTIVE",
    deleteDelegation: "DELETE_DELEGATION",
    searchEmployees: "SEARCH_EMPLOYEES"
  }
});
