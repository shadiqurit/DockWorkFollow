-- Safe for Oracle APEX SQL Workshop (SQL Commands / SQL Scripts), SQLcl, and SQL*Plus.
-- Verifies v2 schema columns, EMPLOYEES.ID numeric columns and FKs, and that all
-- workflow packages, triggers, and views are VALID.

declare
    l_errors number := 0;
    l_cnt    number;

    procedure check_emp_num_col(p_table varchar2, p_col varchar2, p_fk varchar2) is
        l_dt varchar2(30);
        l_fk number;
    begin
        begin
            select data_type into l_dt
              from user_tab_columns
             where table_name = upper(p_table)
               and column_name = upper(p_col);
        exception
            when no_data_found then
                l_dt := 'MISSING';
        end;

        if l_dt <> 'NUMBER' then
            l_errors := l_errors + 1;
            dbms_output.put_line('INVALID COLUMN TYPE: ' || p_table || '.' || p_col ||
                                 ' is ' || l_dt || ' (expected NUMBER referencing EMPLOYEES.ID).');
        end if;

        select count(*) into l_fk
          from user_constraints
         where table_name = upper(p_table)
           and constraint_name = upper(p_fk)
           and constraint_type = 'R'
           and status = 'ENABLED';
        if l_fk = 0 then
            l_errors := l_errors + 1;
            dbms_output.put_line('MISSING/DISABLED FK: ' || p_table || '.' || p_fk ||
                                 ' -> EMPLOYEES(ID).');
        end if;
    end;
begin
    -- Check required v2 schema columns
    select count(*) into l_cnt
      from user_tab_columns
     where table_name = 'DF_NUMBER_FORMAT'
       and column_name in ('COMPANY_ID', 'LOCATION_ID');
    if l_cnt < 2 then
        l_errors := l_errors + 1;
        dbms_output.put_line('MISSING COLUMN: DF_NUMBER_FORMAT.COMPANY_ID / LOCATION_ID (run 17_deploy_engine_v2.sql).');
    end if;

    select count(*) into l_cnt
      from user_tab_columns
     where table_name = 'DF_DOCUMENT_ROUTE'
       and column_name = 'ROUTE_VERSION_NO';
    if l_cnt = 0 then
        l_errors := l_errors + 1;
        dbms_output.put_line('MISSING COLUMN: DF_DOCUMENT_ROUTE.ROUTE_VERSION_NO (run 17_deploy_engine_v2.sql).');
    end if;

    -- Verify all 17 employee reference columns across all 11 DF_* tables are NUMBER + FK -> EMPLOYEES(ID)
    check_emp_num_col('DF_APP_USER',           'EMP_ID',                  'DF_APP_USER_FK1');
    check_emp_num_col('DF_ROLE_ASSIGNMENT',    'EMP_ID',                  'DF_ROLE_ASSIGNMENT_FK2');
    check_emp_num_col('DF_DELEGATION',         'FROM_EMP_ID',             'DF_DELEGATION_FK2');
    check_emp_num_col('DF_DELEGATION',         'TO_EMP_ID',               'DF_DELEGATION_FK3');
    check_emp_num_col('DF_ITEM_EXPERT',        'EMP_ID',                  'DF_ITEM_EXPERT_FK2');
    check_emp_num_col('DF_WORKFLOW_STEP',      'ACTOR_EMP_ID',            'DF_WORKFLOW_STEP_FK2');
    check_emp_num_col('DF_APPROVAL_RULE_STEP', 'ACTOR_EMP_ID',            'DF_APPROVAL_RULE_STEP_FK2');
    check_emp_num_col('DF_DOCUMENT',           'CREATOR_EMP_ID',          'DF_DOCUMENT_FK4');
    check_emp_num_col('DF_DOCUMENT',           'CURRENT_ASSIGNEE_EMP_ID', 'DF_DOCUMENT_FK5');
    check_emp_num_col('DF_DOCUMENT_ROUTE',     'ASSIGNED_EMP_ID',         'DF_DOCUMENT_ROUTE_FK3');
    check_emp_num_col('DF_DOCUMENT_ROUTE',     'DELEGATED_FROM_EMP_ID',   'DF_DOCUMENT_ROUTE_FK4');
    check_emp_num_col('DF_TASK',               'ASSIGNED_TO_EMP_ID',      'DF_TASK_FK5');
    check_emp_num_col('DF_TASK',               'ASSIGNED_BY_EMP_ID',      'DF_TASK_FK6');
    check_emp_num_col('DF_ACTION_HISTORY',     'ACTION_BY_EMP_ID',        'DF_ACTION_HISTORY_FK5');
    check_emp_num_col('DF_ACTION_HISTORY',     'ACTION_TO_EMP_ID',        'DF_ACTION_HISTORY_FK6');
    check_emp_num_col('DF_DISTRIBUTION',       'RECIPIENT_EMP_ID',        'DF_DISTRIBUTION_FK2');
    check_emp_num_col('DF_DISTRIBUTION',       'SENT_BY_EMP_ID',          'DF_DISTRIBUTION_FK3');

    for e in (
        select name, type, line, position, text
          from user_errors
         where name like 'PKG_DF_%'
            or name in ('DF_DOCUMENT_BIU','DF_ACTION_HISTORY_IMMUTABLE',
                        'DF_DOCUMENT_NO_DELETE','DF_ROUTE_NO_DELETE','DF_TASK_NO_DELETE',
                        'DF_TASK_NO_NESTED_REVIEW','DF_APP_USER_EMPLOYEE_CK',
                        'DF_ROLE_ASSIGNMENT_EMPLOYEE_CK','DF_ITEM_EXPERT_EMPLOYEE_CK',
                        'DF_DELEGATION_EMPLOYEE_CK','DF_WORKFLOW_STEP_ACTOR_BIU',
                        'DF_APPROVAL_RULE_STEP_ACTOR_BIU',
                        'DF_DOCUMENT_TYPE_BD','DF_NUMBER_FORMAT_BD','DF_ITEM_BD',
                        'DF_ITEM_EXPERT_BD','DF_ROLE_BD','DF_ROLE_ASSIGNMENT_BD',
                        'DF_DELEGATION_BD','DF_APP_USER_BD','DF_WORKFLOW_BD',
                        'DF_WORKFLOW_STEP_BD','DF_WORKFLOW_CONDITION_BD',
                        'DF_APPROVAL_RULE_BD','DF_APPROVAL_RULE_STEP_BD',
                        'DF_PURCHASE_BD','DF_PURCHASE_ITEM_BD',
                        'DF_DOCUMENT_ATTACHMENT_BD','DF_DOCUMENT_VERSION_BD',
                        'DF_DISTRIBUTION_BD')
         order by name, sequence
    ) loop
        l_errors := l_errors + 1;
        dbms_output.put_line(e.name || ' [' || e.type || '] ' || e.line || ':' ||
                             e.position || ' ' || e.text);
    end loop;

    for o in (
        select object_name, object_type
          from user_objects
         where status <> 'VALID'
           and (object_name like 'PKG_DF_%' or object_name like 'V_DF_%'
                or object_name in ('DF_DOCUMENT_BIU','DF_ACTION_HISTORY_IMMUTABLE',
                    'DF_DOCUMENT_NO_DELETE','DF_ROUTE_NO_DELETE','DF_TASK_NO_DELETE',
                    'DF_TASK_NO_NESTED_REVIEW','DF_APP_USER_EMPLOYEE_CK',
                    'DF_ROLE_ASSIGNMENT_EMPLOYEE_CK','DF_ITEM_EXPERT_EMPLOYEE_CK',
                    'DF_DELEGATION_EMPLOYEE_CK','DF_WORKFLOW_STEP_ACTOR_BIU',
                    'DF_APPROVAL_RULE_STEP_ACTOR_BIU',
                    'DF_DOCUMENT_TYPE_BD','DF_NUMBER_FORMAT_BD','DF_ITEM_BD',
                    'DF_ITEM_EXPERT_BD','DF_ROLE_BD','DF_ROLE_ASSIGNMENT_BD',
                    'DF_DELEGATION_BD','DF_APP_USER_BD','DF_WORKFLOW_BD',
                    'DF_WORKFLOW_STEP_BD','DF_WORKFLOW_CONDITION_BD',
                    'DF_APPROVAL_RULE_BD','DF_APPROVAL_RULE_STEP_BD',
                    'DF_PURCHASE_BD','DF_PURCHASE_ITEM_BD',
                    'DF_DOCUMENT_ATTACHMENT_BD','DF_DOCUMENT_VERSION_BD',
                    'DF_DISTRIBUTION_BD'))
    ) loop
        l_errors := l_errors + 1;
        dbms_output.put_line('INVALID: ' || o.object_type || ' ' || o.object_name);
    end loop;

    if l_errors > 0 then
        raise_application_error(-20999, 'Workflow installation has ' || l_errors || ' compilation/validation errors.');
    end if;
    dbms_output.put_line('OK: Schema v2 columns, all 17 EMPLOYEES.ID FKs, packages, triggers, and views are VALID.');
end;
/
