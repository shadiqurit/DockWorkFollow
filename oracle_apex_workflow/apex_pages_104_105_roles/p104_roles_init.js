/* Page 104 - Roles Master (Execute when Page Loads) */
DFRolesPage.init({
  callbacks: {
    list: "LIST_ROLES",
    save: "SAVE_ROLE",
    toggle: "TOGGLE_ROLE_ACTIVE",
    deleteRole: "DELETE_ROLE"
  }
});
