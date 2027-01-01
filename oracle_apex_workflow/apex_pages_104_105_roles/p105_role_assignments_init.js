/* Page 105 - Role Assignments (Execute when Page Loads) */
DFRoleAssignmentsPage.init({
  callbacks: {
    list: "LIST_ROLE_ASSIGNMENTS",
    save: "SAVE_ROLE_ASSIGNMENT",
    toggle: "TOGGLE_ASSIGNMENT_ACTIVE",
    deleteAssignment: "DELETE_ROLE_ASSIGNMENT",
    searchEmployees: "SEARCH_EMPLOYEES"
  }
});
