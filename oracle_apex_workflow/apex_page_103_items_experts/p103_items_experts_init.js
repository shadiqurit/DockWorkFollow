/* ============================================================================
   Page 103 - Items & Item Experts Studio (Page Load Initialization)
   Paste into: Page 103 -> JavaScript -> Execute when Page Loads
   Requires:   p103_items_experts_global.js loaded in File URLs OR
               Function and Global Variable Declaration.
   ============================================================================ */

DFItemsExpertsPage.init({
  defaultTab: "studio",
  callbacks: {
    list: "LIST_ITEMS_EXPERTS",
    saveItem: "SAVE_ITEM",
    toggleItem: "TOGGLE_ITEM_ACTIVE",
    deleteItem: "DELETE_ITEM",
    saveExpert: "SAVE_ITEM_EXPERT",
    toggleExpert: "TOGGLE_EXPERT_ACTIVE",
    deleteExpert: "DELETE_ITEM_EXPERT",
    promotePrimary: "PROMOTE_EXPERT_PRIMARY",
    searchEmployees: "SEARCH_EMPLOYEES"
  }
});
