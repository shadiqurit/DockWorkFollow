CREATE OR REPLACE FORCE VIEW V_DF_ROLE_ASSIGNMENT_ADMIN
AS
    SELECT ra.assignment_id,
           ra.role_id,
           r.role_code,
           r.role_name,
           ra.emp_id,
           UPPER (e.emp_id)
               emp_code,
           TRIM (e.f_name || ' ' || e.l_name)
               employee_name,
           TRIM (des.designation)
               designation_name,
           e.email,
           CASE WHEN NVL (e.status, 0) = 1 THEN 'Y' ELSE 'N' END
               emp_active_yn,
           ra.company_id,
           COALESCE (ra.company_code, TRIM (co.code))
               company_code,
           TRIM (co.name)
               company_name,
           ra.unit_id,
           COALESCE (ra.unit_code, TRIM (br.code))
               unit_code,
           TRIM (br.name)
               unit_name,
           ra.location_id,
           COALESCE (ra.location_code, TRIM (loc.code))
               location_code,
           TRIM (loc.name)
               location_name,
           ra.department_id,
           COALESCE (ra.department_code, TRIM (dep.dept_name))
               department_code,
           TRIM (dep.dept_name)
               department_name,
           (  CASE WHEN ra.company_id IS NOT NULL THEN 1 ELSE 0 END
            + CASE WHEN ra.unit_id IS NOT NULL THEN 1 ELSE 0 END
            + CASE WHEN ra.location_id IS NOT NULL THEN 1 ELSE 0 END
            + CASE WHEN ra.department_id IS NOT NULL THEN 1 ELSE 0 END)
               scope_specificity,
           CASE
               WHEN     ra.company_id IS NULL
                    AND ra.unit_id IS NULL
                    AND ra.location_id IS NULL
                    AND ra.department_id IS NULL
               THEN
                   'Global (All Scopes)'
               ELSE
                   LTRIM (
                          CASE
                              WHEN ra.company_id IS NOT NULL
                              THEN
                                     ' / Co:'
                                  || COALESCE (TRIM (co.code),
                                               ra.company_code,
                                               TRIM (co.name),
                                               TO_CHAR (ra.company_id))
                          END
                       || CASE
                              WHEN ra.unit_id IS NOT NULL
                              THEN
                                     ' / Br:'
                                  || COALESCE (TRIM (br.name),
                                               TRIM (br.code),
                                               ra.unit_code,
                                               TO_CHAR (ra.unit_id))
                          END
                       || CASE
                              WHEN ra.location_id IS NOT NULL
                              THEN
                                     ' / Loc:'
                                  || COALESCE (TRIM (loc.name),
                                               TRIM (loc.code),
                                               ra.location_code,
                                               TO_CHAR (ra.location_id))
                          END
                       || CASE
                              WHEN ra.department_id IS NOT NULL
                              THEN
                                     ' / Dept:'
                                  || COALESCE (TRIM (dep.dept_name),
                                               ra.department_code,
                                               TO_CHAR (ra.department_id))
                          END,
                       ' /')
           END
               scope_summary,
           ra.priority_no,
           ra.effective_from,
           ra.effective_to,
           ra.active_yn,
           CASE
               WHEN ra.active_yn = 'N'
               THEN
                   'INACTIVE'
               WHEN TRUNC (SYSDATE) < ra.effective_from
               THEN
                   'FUTURE'
               WHEN     ra.effective_to IS NOT NULL
                    AND TRUNC (SYSDATE) > ra.effective_to
               THEN
                   'EXPIRED'
               ELSE
                   'CURRENT'
           END
               effective_status,
           (SELECT COUNT (*)
              FROM df_document_route dr
                   JOIN df_document d ON d.document_id = dr.document_id
                   LEFT JOIN employees ce ON ce.id = d.creator_emp_id
             WHERE     dr.assigned_role_id = ra.role_id
                   AND (   dr.assigned_emp_id = ra.emp_id
                        OR dr.delegated_from_emp_id = ra.emp_id)
                   AND (   ra.company_id IS NULL
                        OR ra.company_id = NVL (d.company_id, ce.com_id))
                   AND (   ra.unit_id IS NULL
                        OR ra.unit_id = NVL (d.unit_id, ce.branch_id))
                   AND (   ra.location_id IS NULL
                        OR ra.location_id = NVL (d.location_id, ce.loc_id))
                   AND (   ra.department_id IS NULL
                        OR ra.department_id = d.department_id
                        OR ra.department_id = ce.dept_id))
               tx_usage_count,
           CASE
               WHEN EXISTS
                        (SELECT 1
                           FROM df_document_route dr
                                JOIN df_document d
                                    ON d.document_id = dr.document_id
                                LEFT JOIN employees ce
                                    ON ce.id = d.creator_emp_id
                          WHERE     dr.assigned_role_id = ra.role_id
                                AND (   dr.assigned_emp_id = ra.emp_id
                                     OR dr.delegated_from_emp_id = ra.emp_id)
                                AND (   ra.company_id IS NULL
                                     OR ra.company_id =
                                        NVL (d.company_id, ce.com_id))
                                AND (   ra.unit_id IS NULL
                                     OR ra.unit_id =
                                        NVL (d.unit_id, ce.branch_id))
                                AND (   ra.location_id IS NULL
                                     OR ra.location_id =
                                        NVL (d.location_id, ce.loc_id))
                                AND (   ra.department_id IS NULL
                                     OR ra.department_id = d.department_id
                                     OR ra.department_id = ce.dept_id))
               THEN
                   'N'
               ELSE
                   'Y'
           END
               can_delete_yn,
           ra.created_by,
           ra.created_at
      FROM df_role_assignment  ra
           JOIN df_role r ON r.role_id = ra.role_id
           LEFT JOIN employees e ON e.id = ra.emp_id
           LEFT JOIN designations des ON des.id = e.desig_id
           LEFT JOIN company co ON co.id = ra.company_id
           LEFT JOIN branch_depo br ON br.id = ra.unit_id
           LEFT JOIN branch_depo loc ON loc.id = ra.location_id
           LEFT JOIN departments dep ON dep.id = ra.department_id;
