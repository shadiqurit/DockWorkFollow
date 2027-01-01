-- Validates the HR and Organization master contract used by the workflow.
-- Makes no changes to HR tables (EMPLOYEES, COMPANY, DEPARTMENTS, DESIGNATIONS, BRANCH_DEPO).
-- Safe for Oracle APEX SQL Workshop, SQLcl, and SQL*Plus.

declare
    l_missing varchar2(4000);
    l_count   number;
begin
    for t in (
        select column_value table_name
          from table(sys.odcivarchar2list(
            'EMPLOYEES', 'COMPANY', 'DEPARTMENTS', 'DESIGNATIONS', 'BRANCH_DEPO'))
    ) loop
        select count(*)
          into l_count
          from all_tables
         where table_name = t.table_name
           and owner in (user, 'HRMS');

        if l_count = 0 then
            select count(*)
              into l_count
              from user_synonyms
             where synonym_name = t.table_name;
        end if;

        if l_count = 0 then
            raise_application_error(-20980,
                'Required HR/Org table ' || t.table_name || ' is not accessible in this schema.');
        end if;
    end loop;

    for c in (
        select column_value column_name
          from table(sys.odcivarchar2list(
            'ID','EMP_ID','F_NAME','L_NAME','DEPT_ID','LOC_ID','BRANCH_ID',
            'DESIG_ID','COM_ID','JOB_ID','STATUS','UPD_DATE'))
         where column_value not in (
            select column_name from user_tab_columns where table_name = 'EMPLOYEES')
    ) loop
        l_missing := l_missing || case when l_missing is null then null else ', ' end || c.column_name;
    end loop;
    if l_missing is not null then
        raise_application_error(-20981, 'EMPLOYEES is missing required columns: ' || l_missing);
    end if;

    execute immediate q'[
        select count(*)
          from employees
         where id is null
    ]' into l_count;
    if l_count > 0 then
        raise_application_error(-20983,
            'EMPLOYEES has rows with NULL ID. Resolve them before installing workflow.');
    end if;

    execute immediate q'[
        select count(*)
          from (select id from employees group by id having count(*) > 1)
    ]' into l_count;
    if l_count > 0 then
        raise_application_error(-20984,
            'EMPLOYEES has duplicate ID values. EMPLOYEES.ID must be unique/primary key.');
    end if;

    execute immediate q'[
        select count(*)
          from (select upper(emp_id) from employees
                 where emp_id is not null and nvl(status,0) = 1
                 group by upper(emp_id) having count(*) > 1)
    ]' into l_count;
    if l_count > 0 then
        raise_application_error(-20982,
            'EMPLOYEES has duplicate active EMP_ID values. Resolve them before installing workflow.');
    end if;

    dbms_output.put_line(
        'HR/Org contract is valid (EMPLOYEES.ID PK + COMPANY + DEPARTMENTS + DESIGNATIONS + BRANCH_DEPO).');
end;
/
