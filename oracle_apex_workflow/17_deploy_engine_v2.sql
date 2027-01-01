-- =============================================================================
-- ONE-CLICK ALL-IN-ONE ENGINE DEPLOYMENT / UPGRADE SCRIPT (v2)
-- Target: Oracle Database 19c / Oracle APEX 21.2 SQL Workshop (SQL Scripts)
-- Safe, idempotent, rerunnable, zero literal ampersands, zero SQL*Plus commands,
-- upgrades all DF_* employee references to NUMBER + FK -> EMPLOYEES(ID),
-- auto-syncs all 22 DF_*_SEQ sequences past MAX(PK), non-destructive seed.
-- =============================================================================

-- =============================================================================
-- BEGIN: 16_upgrade_v2.sql
-- =============================================================================
-- =============================================================================
-- Idempotent Schema Upgrade Script (v2) for Already-Installed Databases
-- Safe for Oracle APEX SQL Workshop, SQLcl, and SQL*Plus.
--
-- Applies:
--   1. Company + Location scoped independent serial numbering on DF_NUMBER_FORMAT
--   2. Route versioning (ROUTE_VERSION_NO) on DF_DOCUMENT_ROUTE for safe
--      route rebuild on creator resubmission without deleting old routes
--   3. Converts all DF_* employee columns from VARCHAR2(30) business codes to
--      NUMBER referencing EMPLOYEES(ID), preserves existing rows by resolving
--      EMPLOYEES.EMP_ID -> EMPLOYEES.ID, adds ACTOR_EMP_ID on step tables,
--      and adds all 17 FOREIGN KEY (...) REFERENCES EMPLOYEES(ID) constraints.
--   4. Synchronizes all 22 DF_*_SEQ sequences above current table MAX(PK).
-- =============================================================================

declare
    l_cnt number;

    function col_exists(p_table varchar2, p_col varchar2) return boolean is
        l_n number;
    begin
        select count(*) into l_n
          from user_tab_columns
         where table_name = upper(p_table)
           and column_name = upper(p_col);
        return l_n > 0;
    end;

    function col_type(p_table varchar2, p_col varchar2) return varchar2 is
        l_dt varchar2(30);
    begin
        select data_type into l_dt
          from user_tab_columns
         where table_name = upper(p_table)
           and column_name = upper(p_col);
        return l_dt;
    exception
        when no_data_found then return null;
    end;

    function constraint_exists(p_table varchar2, p_name varchar2) return boolean is
        l_n number;
    begin
        select count(*) into l_n
          from user_constraints
         where table_name = upper(p_table)
           and constraint_name = upper(p_name);
        return l_n > 0;
    end;

    function index_exists(p_name varchar2) return boolean is
        l_n number;
    begin
        select count(*) into l_n
          from user_indexes
         where index_name = upper(p_name);
        return l_n > 0;
    end;

    procedure set_trigger_state(p_trigger varchar2, p_enable boolean) is
        l_n number;
    begin
        select count(*) into l_n
          from user_triggers
         where trigger_name = upper(p_trigger);
        if l_n > 0 then
            execute immediate 'alter trigger ' || p_trigger ||
                case when p_enable then ' enable' else ' disable' end;
        end if;
    exception
        when others then null;
    end;

    procedure migrate_emp_col(
        p_table    varchar2,
        p_col      varchar2,
        p_not_null boolean
    ) is
        l_dt        varchar2(30);
        l_tmp       varchar2(30);
        l_unmatched number;
    begin
        l_dt := col_type(p_table, p_col);
        if l_dt is null or l_dt = 'NUMBER' then
            return;
        end if;

        l_tmp := substr(upper(p_col), 1, 24) || '__ID';
        if col_exists(p_table, l_tmp) then
            execute immediate 'alter table ' || p_table || ' drop column ' || l_tmp;
        end if;

        execute immediate 'alter table ' || p_table || ' add (' || l_tmp || ' number)';

        execute immediate
            'update ' || p_table || ' t ' ||
            '   set ' || l_tmp || ' = ( ' ||
            '       select id from ( ' ||
            '           select e.id ' ||
            '             from employees e ' ||
            '            where upper(trim(e.emp_id)) = upper(trim(t.' || p_col || ')) ' ||
            '               or (regexp_like(trim(t.' || p_col || '), ''^\d+$'') and e.id = to_number(trim(t.' || p_col || '))) ' ||
            '            order by case when upper(trim(e.emp_id)) = upper(trim(t.' || p_col || ')) then 0 else 1 end, ' ||
            '                     case when nvl(e.status, 0) = 1 then 0 else 1 end, ' ||
            '                     e.upd_date desc nulls last, e.id desc ' ||
            '       ) where rownum = 1 ' ||
            '   ) ' ||
            ' where t.' || p_col || ' is not null';

        execute immediate
            'select count(*) from ' || p_table ||
            ' where ' || p_col || ' is not null and ' || l_tmp || ' is null'
            into l_unmatched;

        if l_unmatched > 0 then
            raise_application_error(-20950,
                'Cannot migrate ' || p_table || '.' || p_col || ': ' || l_unmatched ||
                ' row(s) could not be matched to EMPLOYEES.EMP_ID or EMPLOYEES.ID.');
        end if;

        -- Drop any constraints on this column (unique/check/fk) before dropping old VARCHAR2 column
        for c in (
            select distinct uc.constraint_name
              from user_constraints uc
              join user_cons_columns ucc
                on ucc.constraint_name = uc.constraint_name
               and ucc.table_name = uc.table_name
             where uc.table_name = upper(p_table)
               and ucc.column_name = upper(p_col)
               and uc.constraint_type in ('C', 'U', 'R')
        ) loop
            begin
                execute immediate 'alter table ' || p_table || ' drop constraint "' || c.constraint_name || '"';
            exception
                when others then null;
            end;
        end loop;

        execute immediate 'alter table ' || p_table || ' drop column ' || p_col;
        execute immediate 'alter table ' || p_table || ' rename column ' || l_tmp || ' to ' || p_col;

        if p_not_null then
            execute immediate 'alter table ' || p_table || ' modify (' || p_col || ' not null)';
        end if;
    end;

    procedure ensure_emp_fk(p_table varchar2, p_col varchar2, p_fk_name varchar2) is
    begin
        if not constraint_exists(p_table, p_fk_name) then
            execute immediate
                'alter table ' || p_table || ' add constraint ' || p_fk_name ||
                ' foreign key (' || p_col || ') references employees(id)';
        end if;
    end;

    procedure migrate_step_actor_emp(p_table varchar2, p_ck_name varchar2) is
        l_unmatched number;
    begin
        if not col_exists(p_table, 'ACTOR_EMP_ID') then
            execute immediate 'alter table ' || p_table || ' add (actor_emp_id number)';
        end if;

        execute immediate
            'update ' || p_table || ' s ' ||
            '   set actor_emp_id = ( ' ||
            '       select id from ( ' ||
            '           select e.id ' ||
            '             from employees e ' ||
            '            where (regexp_like(trim(s.actor_id), ''^\d+$'') and e.id = to_number(trim(s.actor_id))) ' ||
            '               or upper(trim(e.emp_id)) = upper(trim(s.actor_id)) ' ||
            '            order by case when regexp_like(trim(s.actor_id), ''^\d+$'') and e.id = to_number(trim(s.actor_id)) then 0 else 1 end, ' ||
            '                     case when nvl(e.status, 0) = 1 then 0 else 1 end, ' ||
            '                     e.upd_date desc nulls last, e.id desc ' ||
            '       ) where rownum = 1 ' ||
            '   ) ' ||
            ' where upper(s.actor_type) = ''EMPLOYEE'' ' ||
            '   and s.actor_emp_id is null ' ||
            '   and trim(s.actor_id) is not null';

        execute immediate
            'select count(*) from ' || p_table ||
            ' where upper(actor_type) = ''EMPLOYEE'' and actor_emp_id is null'
            into l_unmatched;

        if l_unmatched > 0 then
            raise_application_error(-20951,
                'Cannot migrate ' || p_table || '.ACTOR_EMP_ID: ' || l_unmatched ||
                ' EMPLOYEE step row(s) could not be matched to EMPLOYEES.ID.');
        end if;

        execute immediate
            'update ' || p_table ||
            '   set actor_id = to_char(actor_emp_id) ' ||
            ' where upper(actor_type) = ''EMPLOYEE'' ' ||
            '   and actor_emp_id is not null ' ||
            '   and nvl(actor_id, ''~'') <> to_char(actor_emp_id)';

        execute immediate
            'update ' || p_table ||
            '   set actor_emp_id = null ' ||
            ' where upper(actor_type) <> ''EMPLOYEE'' ' ||
            '   and actor_emp_id is not null';

        if not constraint_exists(p_table, p_ck_name) then
            execute immediate
                'alter table ' || p_table || ' add constraint ' || p_ck_name ||
                ' check ((actor_type = ''EMPLOYEE'' and actor_emp_id is not null) or (actor_type <> ''EMPLOYEE'' and actor_emp_id is null))';
        end if;
    end;

    procedure sync_seq(p_seq varchar2, p_table varchar2, p_col varchar2) is
        l_max  number;
        l_curr number;
        l_diff number;
    begin
        execute immediate 'select nvl(max(' || p_col || '), 0) from ' || p_table into l_max;
        execute immediate 'select ' || p_seq || '.nextval from dual' into l_curr;
        if l_curr <= l_max then
            l_diff := l_max - l_curr + 1;
            execute immediate 'alter sequence ' || p_seq || ' increment by ' || l_diff;
            execute immediate 'select ' || p_seq || '.nextval from dual' into l_curr;
            execute immediate 'alter sequence ' || p_seq || ' increment by 1';
        end if;
    exception
        when others then
            -- Ensure increment is always restored to 1 on any error
            begin
                execute immediate 'alter sequence ' || p_seq || ' increment by 1';
            exception when others then null;
            end;
            raise;
    end;

    procedure restore_triggers is
    begin
        set_trigger_state('DF_ACTION_HISTORY_IMMUTABLE', true);
        set_trigger_state('DF_DOCUMENT_BIU', true);
        set_trigger_state('DF_APP_USER_EMPLOYEE_CK', true);
        set_trigger_state('DF_ROLE_ASSIGNMENT_EMPLOYEE_CK', true);
        set_trigger_state('DF_ITEM_EXPERT_EMPLOYEE_CK', true);
        set_trigger_state('DF_DELEGATION_EMPLOYEE_CK', true);
        set_trigger_state('DF_WORKFLOW_STEP_ACTOR_BIU', true);
        set_trigger_state('DF_APPROVAL_RULE_STEP_ACTOR_BIU', true);
    end;
begin
    -- 1. Upgrade DF_NUMBER_FORMAT for Company + Location separate serials
    if not col_exists('DF_NUMBER_FORMAT', 'COMPANY_ID') then
        execute immediate 'alter table df_number_format add (company_id number)';
    end if;
    if not col_exists('DF_NUMBER_FORMAT', 'COMPANY_CODE') then
        execute immediate 'alter table df_number_format add (company_code varchar2(30))';
    end if;
    if not col_exists('DF_NUMBER_FORMAT', 'LOCATION_ID') then
        execute immediate 'alter table df_number_format add (location_id number)';
    end if;
    if not col_exists('DF_NUMBER_FORMAT', 'LOCATION_CODE') then
        execute immediate 'alter table df_number_format add (location_code varchar2(30))';
    end if;

    execute immediate q'[
        alter table df_number_format
        modify format_mask varchar2(100) default '{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}'
    ]';

    -- Upgrade untouched default masks on global templates to include {COMP}-{LOC}
    execute immediate q'[
        update df_number_format
           set format_mask = '{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}'
         where format_mask = '{PREFIX}-{YYYYMM}/{SEQ}'
           and company_id is null
           and location_id is null
    ]';

    if constraint_exists('DF_NUMBER_FORMAT', 'DF_NUMBER_FORMAT_U1') then
        execute immediate 'alter table df_number_format drop constraint df_number_format_u1';
    end if;

    if not index_exists('DF_NUMBER_FORMAT_U_SCOPE') then
        execute immediate
            'create unique index df_number_format_u_scope on df_number_format(type_id, nvl(company_id, -1), nvl(location_id, -1))';
    end if;

    -- 2. Upgrade DF_DOCUMENT_ROUTE for ROUTE_VERSION_NO
    if not col_exists('DF_DOCUMENT_ROUTE', 'ROUTE_VERSION_NO') then
        execute immediate
            'alter table df_document_route add (route_version_no number default 1 not null)';
    end if;

    select count(*)
      into l_cnt
      from user_cons_columns
     where table_name = 'DF_DOCUMENT_ROUTE'
       and constraint_name = 'DF_DOCUMENT_ROUTE_U1'
       and column_name = 'ROUTE_VERSION_NO';

    if l_cnt = 0 then
        if constraint_exists('DF_DOCUMENT_ROUTE', 'DF_DOCUMENT_ROUTE_U1') then
            execute immediate 'alter table df_document_route drop constraint df_document_route_u1';
        end if;
        execute immediate
            'alter table df_document_route add constraint df_document_route_u1 unique (document_id, route_version_no, step_no)';
    end if;

    if index_exists('DF_DOCUMENT_ROUTE_I1') then
        select count(*)
          into l_cnt
          from user_ind_columns
         where index_name = 'DF_DOCUMENT_ROUTE_I1'
           and column_name = 'ROUTE_VERSION_NO';
        if l_cnt = 0 then
            execute immediate 'drop index df_document_route_i1';
            execute immediate
                'create index df_document_route_i1 on df_document_route(document_id, route_version_no, step_no, status)';
        end if;
    else
        execute immediate
            'create index df_document_route_i1 on df_document_route(document_id, route_version_no, step_no, status)';
    end if;

    -- 3. Upgrade all DF_* employee columns to NUMBER referencing EMPLOYEES(ID)
    set_trigger_state('DF_ACTION_HISTORY_IMMUTABLE', false);
    set_trigger_state('DF_DOCUMENT_BIU', false);
    set_trigger_state('DF_APP_USER_EMPLOYEE_CK', false);
    set_trigger_state('DF_ROLE_ASSIGNMENT_EMPLOYEE_CK', false);
    set_trigger_state('DF_ITEM_EXPERT_EMPLOYEE_CK', false);
    set_trigger_state('DF_DELEGATION_EMPLOYEE_CK', false);
    set_trigger_state('DF_WORKFLOW_STEP_ACTOR_BIU', false);
    set_trigger_state('DF_APPROVAL_RULE_STEP_ACTOR_BIU', false);

    migrate_emp_col('DF_APP_USER',       'EMP_ID',                  true);
    migrate_emp_col('DF_ROLE_ASSIGNMENT','EMP_ID',                  true);
    migrate_emp_col('DF_DELEGATION',     'FROM_EMP_ID',             true);
    migrate_emp_col('DF_DELEGATION',     'TO_EMP_ID',               true);
    migrate_emp_col('DF_ITEM_EXPERT',    'EMP_ID',                  true);
    migrate_emp_col('DF_DOCUMENT',       'CREATOR_EMP_ID',          true);
    migrate_emp_col('DF_DOCUMENT',       'CURRENT_ASSIGNEE_EMP_ID', false);
    migrate_emp_col('DF_DOCUMENT_ROUTE', 'ASSIGNED_EMP_ID',         true);
    migrate_emp_col('DF_DOCUMENT_ROUTE', 'DELEGATED_FROM_EMP_ID',   false);
    migrate_emp_col('DF_TASK',           'ASSIGNED_TO_EMP_ID',      true);
    migrate_emp_col('DF_TASK',           'ASSIGNED_BY_EMP_ID',      false);
    migrate_emp_col('DF_ACTION_HISTORY', 'ACTION_BY_EMP_ID',        true);
    migrate_emp_col('DF_ACTION_HISTORY', 'ACTION_TO_EMP_ID',        false);
    migrate_emp_col('DF_DISTRIBUTION',   'RECIPIENT_EMP_ID',        false);
    migrate_emp_col('DF_DISTRIBUTION',   'SENT_BY_EMP_ID',          true);

    migrate_step_actor_emp('DF_WORKFLOW_STEP',      'DF_WORKFLOW_STEP_ACTOR_EMP_CK');
    migrate_step_actor_emp('DF_APPROVAL_RULE_STEP', 'DF_APR_RULE_STEP_ACTOR_EMP_CK');

    -- Restore table constraints that may have been dropped during VARCHAR2 -> NUMBER conversion
    if not constraint_exists('DF_APP_USER', 'DF_APP_USER_U2') then
        execute immediate 'alter table df_app_user add constraint df_app_user_u2 unique (emp_id)';
    end if;
    if not constraint_exists('DF_DELEGATION', 'DF_DELEGATION_SELF_CK') then
        execute immediate 'alter table df_delegation add constraint df_delegation_self_ck check (from_emp_id <> to_emp_id)';
    end if;
    if not constraint_exists('DF_DISTRIBUTION', 'DF_DISTRIBUTION_RECIPIENT_CK') then
        execute immediate q'[
            alter table df_distribution add constraint df_distribution_recipient_ck check (
                (recipient_type = 'EMPLOYEE' and recipient_emp_id is not null
                 and recipient_dept_id is null and recipient_dept_code is null) or
                (recipient_type = 'DEPARTMENT' and recipient_dept_id is not null and recipient_emp_id is null))
        ]';
    end if;

    -- Restore / add employee indexes
    if not index_exists('DF_ROLE_ASSIGNMENT_I2') then
        execute immediate 'create index df_role_assignment_i2 on df_role_assignment(emp_id, active_yn)';
    end if;
    if not index_exists('DF_DELEGATION_I1') then
        execute immediate 'create index df_delegation_i1 on df_delegation(from_emp_id, active_yn, start_date, end_date)';
    end if;
    if not index_exists('DF_ITEM_EXPERT_I2') then
        execute immediate 'create index df_item_expert_i2 on df_item_expert(emp_id, active_yn)';
    end if;
    if not index_exists('DF_DOCUMENT_I1') then
        execute immediate 'create index df_document_i1 on df_document(current_status, current_assignee_emp_id)';
    end if;
    if not index_exists('DF_DOCUMENT_I2') then
        execute immediate 'create index df_document_i2 on df_document(creator_emp_id, created_at)';
    end if;
    if not index_exists('DF_TASK_I1') then
        execute immediate 'create index df_task_i1 on df_task(assigned_to_emp_id, status, task_type)';
    end if;
    if not index_exists('DF_DISTRIBUTION_I1') then
        execute immediate 'create index df_distribution_i1 on df_distribution(recipient_emp_id, delivery_status)';
    end if;

    -- Add all 17 FOREIGN KEY constraints referencing EMPLOYEES(ID)
    ensure_emp_fk('DF_APP_USER',           'EMP_ID',                  'DF_APP_USER_FK1');
    ensure_emp_fk('DF_ROLE_ASSIGNMENT',    'EMP_ID',                  'DF_ROLE_ASSIGNMENT_FK2');
    ensure_emp_fk('DF_DELEGATION',         'FROM_EMP_ID',             'DF_DELEGATION_FK2');
    ensure_emp_fk('DF_DELEGATION',         'TO_EMP_ID',               'DF_DELEGATION_FK3');
    ensure_emp_fk('DF_ITEM_EXPERT',        'EMP_ID',                  'DF_ITEM_EXPERT_FK2');
    ensure_emp_fk('DF_WORKFLOW_STEP',      'ACTOR_EMP_ID',            'DF_WORKFLOW_STEP_FK2');
    ensure_emp_fk('DF_APPROVAL_RULE_STEP', 'ACTOR_EMP_ID',            'DF_APPROVAL_RULE_STEP_FK2');
    ensure_emp_fk('DF_DOCUMENT',           'CREATOR_EMP_ID',          'DF_DOCUMENT_FK4');
    ensure_emp_fk('DF_DOCUMENT',           'CURRENT_ASSIGNEE_EMP_ID', 'DF_DOCUMENT_FK5');
    ensure_emp_fk('DF_DOCUMENT_ROUTE',     'ASSIGNED_EMP_ID',         'DF_DOCUMENT_ROUTE_FK3');
    ensure_emp_fk('DF_DOCUMENT_ROUTE',     'DELEGATED_FROM_EMP_ID',   'DF_DOCUMENT_ROUTE_FK4');
    ensure_emp_fk('DF_TASK',               'ASSIGNED_TO_EMP_ID',      'DF_TASK_FK5');
    ensure_emp_fk('DF_TASK',               'ASSIGNED_BY_EMP_ID',      'DF_TASK_FK6');
    ensure_emp_fk('DF_ACTION_HISTORY',     'ACTION_BY_EMP_ID',        'DF_ACTION_HISTORY_FK5');
    ensure_emp_fk('DF_ACTION_HISTORY',     'ACTION_TO_EMP_ID',        'DF_ACTION_HISTORY_FK6');
    ensure_emp_fk('DF_DISTRIBUTION',       'RECIPIENT_EMP_ID',        'DF_DISTRIBUTION_FK2');
    ensure_emp_fk('DF_DISTRIBUTION',       'SENT_BY_EMP_ID',          'DF_DISTRIBUTION_FK3');

    restore_triggers;

    -- 4. Synchronize all DF_*_SEQ sequences above current table MAX(PK)
    sync_seq('DF_ROLE_SEQ',               'DF_ROLE',                'ROLE_ID');
    sync_seq('DF_DOCUMENT_TYPE_SEQ',      'DF_DOCUMENT_TYPE',       'TYPE_ID');
    sync_seq('DF_APP_USER_SEQ',           'DF_APP_USER',            'APP_USER_ID');
    sync_seq('DF_ROLE_ASSIGNMENT_SEQ',    'DF_ROLE_ASSIGNMENT',     'ASSIGNMENT_ID');
    sync_seq('DF_DELEGATION_SEQ',         'DF_DELEGATION',          'DELEGATION_ID');
    sync_seq('DF_ITEM_SEQ',               'DF_ITEM',                'ITEM_ID');
    sync_seq('DF_ITEM_EXPERT_SEQ',        'DF_ITEM_EXPERT',         'ITEM_EXPERT_ID');
    sync_seq('DF_WORKFLOW_SEQ',           'DF_WORKFLOW',            'WORKFLOW_ID');
    sync_seq('DF_WORKFLOW_STEP_SEQ',      'DF_WORKFLOW_STEP',       'STEP_ID');
    sync_seq('DF_WORKFLOW_CONDITION_SEQ', 'DF_WORKFLOW_CONDITION',  'CONDITION_ID');
    sync_seq('DF_APPROVAL_RULE_SEQ',      'DF_APPROVAL_RULE',       'RULE_ID');
    sync_seq('DF_APPROVAL_RULE_STEP_SEQ', 'DF_APPROVAL_RULE_STEP',  'RULE_STEP_ID');
    sync_seq('DF_NUMBER_FORMAT_SEQ',      'DF_NUMBER_FORMAT',       'NUMBER_FORMAT_ID');
    sync_seq('DF_DOCUMENT_SEQ',           'DF_DOCUMENT',            'DOCUMENT_ID');
    sync_seq('DF_PURCHASE_SEQ',           'DF_PURCHASE',            'PURCHASE_ID');
    sync_seq('DF_PURCHASE_ITEM_SEQ',      'DF_PURCHASE_ITEM',       'PURCHASE_ITEM_ID');
    sync_seq('DF_DOCUMENT_VERSION_SEQ',   'DF_DOCUMENT_VERSION',    'VERSION_ID');
    sync_seq('DF_ATTACHMENT_SEQ',         'DF_DOCUMENT_ATTACHMENT', 'ATTACHMENT_ID');
    sync_seq('DF_ROUTE_SEQ',              'DF_DOCUMENT_ROUTE',      'ROUTE_ID');
    sync_seq('DF_TASK_SEQ',               'DF_TASK',                'TASK_ID');
    sync_seq('DF_ACTION_HISTORY_SEQ',     'DF_ACTION_HISTORY',      'ACTION_ID');
    sync_seq('DF_DISTRIBUTION_SEQ',       'DF_DISTRIBUTION',        'DISTRIBUTION_ID');

    commit;
    dbms_output.put_line('Schema v2 upgrade, EMPLOYEES.ID FK migration, and sequence sync complete.');
exception
    when others then
        restore_triggers;
        raise;
end;
/

-- =============================================================================
-- BEGIN: 02_triggers.sql
-- =============================================================================
-- Workflow changes are performed by packages. Triggers only enforce audit safety.

create or replace trigger df_document_biu
before insert or update on df_document
for each row
begin
    if inserting then
        :new.created_at := nvl(:new.created_at, systimestamp);
        :new.created_by := nvl(:new.created_by,
            coalesce(sys_context('APEX$SESSION','APP_USER'), sys_context('USERENV','SESSION_USER')));
    else
        :new.updated_at := systimestamp;
        :new.updated_by := coalesce(sys_context('APEX$SESSION','APP_USER'), sys_context('USERENV','SESSION_USER'));
        :new.lock_version := :old.lock_version + 1;
    end if;
end;
/

create or replace trigger df_action_history_immutable
before update or delete on df_action_history
begin
    raise_application_error(-20090, 'DF_ACTION_HISTORY is immutable; UPDATE and DELETE are not allowed.');
end;
/

create or replace trigger df_document_no_delete
before delete on df_document
begin
    raise_application_error(-20091, 'Documents cannot be deleted. Use CANCELLED status.');
end;
/

create or replace trigger df_route_no_delete
before delete on df_document_route
begin
    raise_application_error(-20092, 'Route snapshots cannot be deleted. Use CANCELLED status.');
end;
/

create or replace trigger df_task_no_delete
before delete on df_task
begin
    raise_application_error(-20093, 'Tasks cannot be deleted. Use CANCELLED status.');
end;
/

create or replace trigger df_task_no_nested_review
for insert or update of parent_task_id, task_type on df_task
compound trigger
    type t_parent_ids is table of number index by pls_integer;
    g_parent_ids t_parent_ids;
    g_count pls_integer := 0;

    before each row is
    begin
        if :new.task_type = 'REVIEW' then
            g_count := g_count + 1;
            g_parent_ids(g_count) := :new.parent_task_id;
        end if;
    end before each row;

    after statement is
        l_parent_type df_task.task_type%type;
    begin
        if g_count > 0 then
            for i in 1 .. g_count loop
                begin
                    select task_type into l_parent_type
                      from df_task where task_id = g_parent_ids(i);
                exception when no_data_found then
                    raise_application_error(-20095, 'Review parent workflow task was not found.');
                end;
                if l_parent_type <> 'WORKFLOW' then
                    raise_application_error(-20094, 'Nested review is disabled; a review must belong to a workflow task.');
                end if;
            end loop;
        end if;
    end after statement;
end;
/

create or replace trigger df_app_user_employee_ck
before insert or update of emp_id on df_app_user
for each row
declare
    l_count number;
begin
    select count(*) into l_count from employees e
     where e.id = :new.emp_id and nvl(e.status,0) = 1;
    if l_count <> 1 then
        raise_application_error(-20096, 'DF_APP_USER requires one active EMPLOYEES.ID.');
    end if;
end;
/

create or replace trigger df_role_assignment_employee_ck
before insert or update of emp_id on df_role_assignment
for each row
declare
    l_count number;
begin
    select count(*) into l_count from employees e
     where e.id = :new.emp_id and nvl(e.status,0) = 1;
    if l_count <> 1 then
        raise_application_error(-20097, 'Role assignment requires one active EMPLOYEES.ID.');
    end if;
end;
/

create or replace trigger df_item_expert_employee_ck
before insert or update of emp_id on df_item_expert
for each row
declare
    l_count number;
begin
    select count(*) into l_count from employees e
     where e.id = :new.emp_id and nvl(e.status,0) = 1;
    if l_count <> 1 then
        raise_application_error(-20098, 'Item expert requires one active EMPLOYEES.ID.');
    end if;
end;
/

create or replace trigger df_delegation_employee_ck
before insert or update of from_emp_id, to_emp_id on df_delegation
for each row
declare
    l_count number;
begin
    select count(*) into l_count from employees e
     where e.id in (:new.from_emp_id, :new.to_emp_id)
       and nvl(e.status,0) = 1;
    if l_count <> 2 then
        raise_application_error(-20099, 'Delegation requires two active EMPLOYEES.ID values.');
    end if;
end;
/

create or replace trigger df_workflow_step_actor_biu
before insert or update of actor_type, actor_id, actor_emp_id on df_workflow_step
for each row
declare
    l_emp_id number;
begin
    if upper(trim(:new.actor_type)) = 'EMPLOYEE' then
        if :new.actor_emp_id is null and trim(:new.actor_id) is not null then
            if regexp_like(trim(:new.actor_id), '^\d+$') then
                :new.actor_emp_id := to_number(trim(:new.actor_id));
            else
                begin
                    select id into l_emp_id
                      from (
                            select e.id
                              from employees e
                             where upper(e.emp_id) = upper(trim(:new.actor_id))
                             order by case when nvl(e.status,0) = 1 then 0 else 1 end,
                                      e.upd_date desc nulls last, e.id desc
                           )
                     where rownum = 1;
                    :new.actor_emp_id := l_emp_id;
                exception
                    when no_data_found then
                        raise_application_error(-20096, 'Workflow step EMPLOYEE actor not found in EMPLOYEES: ' || :new.actor_id);
                end;
            end if;
        end if;
        if :new.actor_emp_id is not null then
            :new.actor_id := to_char(:new.actor_emp_id);
        end if;
    else
        :new.actor_emp_id := null;
    end if;
end;
/

create or replace trigger df_approval_rule_step_actor_biu
before insert or update of actor_type, actor_id, actor_emp_id on df_approval_rule_step
for each row
declare
    l_emp_id number;
begin
    if upper(trim(:new.actor_type)) = 'EMPLOYEE' then
        if :new.actor_emp_id is null and trim(:new.actor_id) is not null then
            if regexp_like(trim(:new.actor_id), '^\d+$') then
                :new.actor_emp_id := to_number(trim(:new.actor_id));
            else
                begin
                    select id into l_emp_id
                      from (
                            select e.id
                              from employees e
                             where upper(e.emp_id) = upper(trim(:new.actor_id))
                             order by case when nvl(e.status,0) = 1 then 0 else 1 end,
                                      e.upd_date desc nulls last, e.id desc
                           )
                     where rownum = 1;
                    :new.actor_emp_id := l_emp_id;
                exception
                    when no_data_found then
                        raise_application_error(-20096, 'Approval rule step EMPLOYEE actor not found in EMPLOYEES: ' || :new.actor_id);
                end;
            end if;
        end if;
        if :new.actor_emp_id is not null then
            :new.actor_id := to_char(:new.actor_emp_id);
        end if;
    else
        :new.actor_emp_id := null;
    end if;
end;
/

-- =============================================================================
-- BEGIN: 03_core_packages.sql
-- =============================================================================
create or replace package pkg_df_history authid definer as
    procedure log_action(
        p_document_id      in number,
        p_action_type      in varchar2,
        p_action_by_emp_id in number,
        p_action_to_emp_id in number default null,
        p_route_id         in number default null,
        p_task_id          in number default null,
        p_from_status      in varchar2 default null,
        p_to_status        in varchar2 default null,
        p_comments         in varchar2 default null,
        p_parent_action_id in number default null);
end pkg_df_history;
/

create or replace package body pkg_df_history as
    procedure log_action(
        p_document_id      in number,
        p_action_type      in varchar2,
        p_action_by_emp_id in number,
        p_action_to_emp_id in number default null,
        p_route_id         in number default null,
        p_task_id          in number default null,
        p_from_status      in varchar2 default null,
        p_to_status        in varchar2 default null,
        p_comments         in varchar2 default null,
        p_parent_action_id in number default null) is
        l_remote_address varchar2(64);
    begin
        begin
            l_remote_address := sys_context('USERENV','IP_ADDRESS');
        exception
            when others then
                l_remote_address := null;
        end;

        if p_document_id is null or p_action_by_emp_id is null then
            raise_application_error(-20001, 'Document and acting employee are required for history.');
        end if;

        insert into df_action_history(
            document_id, route_id, task_id, action_type,
            action_by_emp_id, action_to_emp_id, from_status, to_status,
            comments, parent_action_id, ip_address, apex_session_id, app_user)
        values (
            p_document_id, p_route_id, p_task_id, upper(trim(p_action_type)),
            p_action_by_emp_id, p_action_to_emp_id,
            upper(trim(p_from_status)), upper(trim(p_to_status)),
            p_comments, p_parent_action_id, l_remote_address,
            sys_context('APEX$SESSION','APP_SESSION'),
            coalesce(sys_context('APEX$SESSION','APP_USER'), sys_context('USERENV','SESSION_USER')));
    end log_action;
end pkg_df_history;
/

create or replace package pkg_df_actor authid definer as
    function is_active_employee(p_emp_id in number) return varchar2;

    function get_role_employee(
        p_role_code   in varchar2,
        p_document_id in number,
        p_role_id     out number) return number;

    function get_department_head(p_document_id in number, p_role_id out number) return number;
    function get_item_expert(p_document_id in number) return number;
    function get_concerned_ed(p_document_id in number, p_role_id out number) return number;

    function resolve_actor(
        p_actor_type            in varchar2,
        p_actor_id              in varchar2,
        p_document_id           in number,
        p_role_id               out number,
        p_delegated_from_emp_id out number) return number;

    function resolve_actor_for_display(
        p_actor_type  in varchar2,
        p_actor_id    in varchar2,
        p_document_id in number) return number;
end pkg_df_actor;
/

create or replace package body pkg_df_actor as
    function is_active_employee(p_emp_id in number) return varchar2 is
        l_count number;
    begin
        if p_emp_id is null then
            return 'N';
        end if;
        select count(*) into l_count
          from employees e
         where e.id = p_emp_id
           and nvl(e.status, 0) = 1;
        return case when l_count > 0 then 'Y' else 'N' end;
    end is_active_employee;

    function get_role_employee(
        p_role_code   in varchar2,
        p_document_id in number,
        p_role_id     out number) return number is
        l_emp_id number;
    begin
        select role_id, emp_id
          into p_role_id, l_emp_id
          from (
                select r.role_id, ra.emp_id,
                       (case when ra.company_id  is not null then 1 else 0 end +
                        case when ra.unit_id     is not null then 1 else 0 end +
                        case when ra.location_id is not null then 1 else 0 end +
                        case when ra.department_id is not null then 1 else 0 end) specificity,
                       ra.priority_no, ra.effective_from
                  from df_role r
                  join df_role_assignment ra on ra.role_id = r.role_id
                  join df_document d on d.document_id = p_document_id
                  join employees e on e.id = ra.emp_id
                 where r.role_code = upper(trim(p_role_code))
                   and r.active_yn = 'Y'
                   and ra.active_yn = 'Y'
                   and nvl(e.status, 0) = 1
                   and trunc(sysdate) between ra.effective_from and nvl(ra.effective_to, date '2999-12-31')
                   and (ra.company_id is null or ra.company_id = d.company_id)
                   and (ra.unit_id is null or ra.unit_id = d.unit_id)
                   and (ra.location_id is null or ra.location_id = d.location_id)
                   and (ra.department_id is null or ra.department_id = d.department_id)
                 order by specificity desc, ra.priority_no, ra.effective_from desc, ra.assignment_id
               )
         where rownum = 1;
        return l_emp_id;
    exception
        when no_data_found then
            raise_application_error(-20002,
                'No active role assignment for ' || upper(trim(p_role_code)) ||
                ' and document ' || p_document_id || '.');
    end get_role_employee;

    function get_department_head(p_document_id in number, p_role_id out number) return number is
        l_emp_id number;
    begin
        -- Always resolve the applicant's (creator's) own Department Head first,
        -- matching creator's company, unit, location, and department from EMPLOYEES
        -- (falling back to DF_DOCUMENT scope columns if any employee column is null).
        select role_id, emp_id
          into p_role_id, l_emp_id
          from (
                select r.role_id, ra.emp_id,
                       (case when ra.company_id  is not null then 1 else 0 end +
                        case when ra.unit_id     is not null then 1 else 0 end +
                        case when ra.location_id is not null then 1 else 0 end +
                        case when ra.department_id is not null then 1 else 0 end) specificity,
                       ra.priority_no, ra.effective_from
                  from df_role r
                  join df_role_assignment ra on ra.role_id = r.role_id
                  join df_document d on d.document_id = p_document_id
                  left join employees ce on ce.id = d.creator_emp_id
                                        and nvl(ce.status, 0) = 1
                  join employees e on e.id = ra.emp_id
                 where r.role_code = 'DEPT_HEAD'
                   and r.active_yn = 'Y'
                   and ra.active_yn = 'Y'
                   and nvl(e.status, 0) = 1
                   and trunc(sysdate) between ra.effective_from and nvl(ra.effective_to, date '2999-12-31')
                   and (ra.company_id is null or ra.company_id = nvl(d.company_id, ce.com_id))
                   and (ra.unit_id is null or ra.unit_id = nvl(d.unit_id, ce.branch_id))
                   and (ra.location_id is null or ra.location_id = nvl(d.location_id, ce.loc_id))
                   and (ra.department_id is null or ra.department_id = nvl(ce.dept_id, d.department_id))
                 order by specificity desc, ra.priority_no, ra.effective_from desc, ra.assignment_id
               )
         where rownum = 1;
        return l_emp_id;
    exception
        when no_data_found then
            raise_application_error(-20002,
                'No active DEPT_HEAD role assignment for applicant of document ' || p_document_id || '.');
    end;

    function get_concerned_ed(p_document_id in number, p_role_id out number) return number is
    begin
        return get_role_employee('CONCERNED_ED', p_document_id, p_role_id);
    end;

    function get_item_expert(p_document_id in number) return number is
        l_emp_id number;
    begin
        select emp_id
          into l_emp_id
          from (
                select ie.emp_id,
                       (case when ie.company_id is not null then 1 else 0 end +
                        case when ie.unit_id is not null then 1 else 0 end +
                        case when ie.location_id is not null then 1 else 0 end) specificity,
                       ie.primary_yn, ie.priority_no, ie.effective_from
                  from df_purchase p
                  join df_document d on d.document_id = p.document_id
                  join df_item_expert ie on ie.item_id = p.primary_item_id
                  join employees e on e.id = ie.emp_id
                 where p.document_id = p_document_id
                   and ie.active_yn = 'Y'
                   and nvl(e.status, 0) = 1
                   and trunc(sysdate) between ie.effective_from and nvl(ie.effective_to, date '2999-12-31')
                   and (ie.company_id is null or ie.company_id = d.company_id)
                   and (ie.unit_id is null or ie.unit_id = d.unit_id)
                   and (ie.location_id is null or ie.location_id = d.location_id)
                 order by specificity desc, ie.primary_yn desc, ie.priority_no,
                          ie.effective_from desc, ie.item_expert_id
               )
         where rownum = 1;
        return l_emp_id;
    exception
        when no_data_found then
            raise_application_error(-20003,
                'No active primary item expert for document ' || p_document_id || '.');
    end get_item_expert;

    function apply_delegation(
        p_emp_id       in number,
        p_role_id      in number,
        p_original_emp out number) return number is
        l_delegate number;
    begin
        p_original_emp := null;
        select to_emp_id
          into l_delegate
          from (
                select d.to_emp_id,
                       case when d.role_id = p_role_id then 0 else 1 end role_order,
                       d.start_date, d.delegation_id
                  from df_delegation d
                  join employees e on e.id = d.to_emp_id
                 where d.from_emp_id = p_emp_id
                   and d.active_yn = 'Y'
                   and nvl(e.status, 0) = 1
                   and trunc(sysdate) between d.start_date and d.end_date
                   and (d.role_id is null or d.role_id = p_role_id)
                 order by role_order, d.start_date desc, d.delegation_id
               )
         where rownum = 1;
        p_original_emp := p_emp_id;
        return l_delegate;
    exception when no_data_found then
        return p_emp_id;
    end apply_delegation;

    function resolve_actor(
        p_actor_type            in varchar2,
        p_actor_id              in varchar2,
        p_document_id           in number,
        p_role_id               out number,
        p_delegated_from_emp_id out number) return number is
        l_emp_id number;
        l_type   varchar2(30) := upper(trim(p_actor_type));
        l_raw    varchar2(60) := trim(p_actor_id);
    begin
        p_role_id := null;
        p_delegated_from_emp_id := null;

        case l_type
            when 'EMPLOYEE' then
                if l_raw is null then
                    raise_application_error(-20004, 'EMPLOYEE actor requires ACTOR_ID (EMPLOYEES.ID).');
                end if;
                if regexp_like(l_raw, '^\d+$') then
                    l_emp_id := to_number(l_raw);
                else
                    begin
                        select e.id into l_emp_id
                          from employees e
                         where upper(e.emp_id) = upper(l_raw)
                           and nvl(e.status, 0) = 1
                           and rownum = 1;
                    exception
                        when no_data_found then
                            raise_application_error(-20006, 'Employee is missing or inactive: ' || l_raw);
                    end;
                end if;
                if is_active_employee(l_emp_id) <> 'Y' then
                    raise_application_error(-20006, 'Employee is missing or inactive: ' || l_emp_id);
                end if;
            when 'ROLE' then
                l_emp_id := get_role_employee(p_actor_id, p_document_id, p_role_id);
            when 'DEPT_HEAD' then
                l_emp_id := get_department_head(p_document_id, p_role_id);
            when 'ITEM_EXPERT' then
                l_emp_id := get_item_expert(p_document_id);
            when 'CONCERNED_ED' then
                l_emp_id := get_concerned_ed(p_document_id, p_role_id);
            when 'DOCUMENT_CREATOR' then
                select creator_emp_id into l_emp_id
                  from df_document where document_id = p_document_id;
            else
                raise_application_error(-20005, 'Unsupported actor type: ' || l_type);
        end case;

        return apply_delegation(l_emp_id, p_role_id, p_delegated_from_emp_id);
    end resolve_actor;

    function resolve_actor_for_display(
        p_actor_type  in varchar2,
        p_actor_id    in varchar2,
        p_document_id in number) return number is
        l_role_id number;
        l_delegated_from number;
    begin
        return resolve_actor(p_actor_type, p_actor_id, p_document_id,
            l_role_id, l_delegated_from);
    end resolve_actor_for_display;
end pkg_df_actor;
/

create or replace package pkg_df_security authid definer as
    function current_emp_id return number;
    function is_super_admin(p_emp_id number default null) return varchar2;
    procedure assert_super_admin(
        p_emp_id number   default null,
        p_action varchar2 default 'delete records');
    procedure begin_super_admin_delete(
        p_emp_id number   default null,
        p_action varchar2 default 'delete records');
    procedure end_super_admin_delete;
    function is_authorized_draft_delete return varchar2;
    function has_pending_workflow_task(p_document_id number, p_emp_id number default null) return varchar2;
    function has_pending_review(p_document_id number, p_emp_id number default null) return varchar2;
    function can_view_document(p_document_id number, p_emp_id number default null) return varchar2;
end pkg_df_security;
/

create or replace package body pkg_df_security as
    g_delete_depth  pls_integer := 0;
    g_delete_emp_id number      := null;

    function current_emp_id return number is
        l_emp_id number;
        l_user varchar2(255) := coalesce(sys_context('APEX$SESSION','APP_USER'),
                                         sys_context('USERENV','SESSION_USER'));
    begin
        -- Optional alias mapping: use this when APP_USER is not EMPLOYEES.EMP_ID.
        begin
            select a.emp_id
              into l_emp_id
              from df_app_user a
              join employees e on e.id = a.emp_id
             where upper(a.app_username) = upper(trim(l_user))
               and a.active_yn = 'Y'
               and nvl(e.status,0) = 1
               and rownum = 1;

            return l_emp_id;
        exception
            when no_data_found then
                null;
        end;

        -- Page 9999 authenticates with EMPLOYEES.EMP_ID; resolve directly to EMPLOYEES.ID.
        begin
            select e.id
              into l_emp_id
              from employees e
             where upper(e.emp_id) = upper(trim(l_user))
               and nvl(e.status,0) = 1
               and rownum = 1;

            return l_emp_id;
        exception
            when no_data_found then
                null;
        end;

        -- Fallback when session APP_USER is a numeric EMPLOYEES.ID
        if regexp_like(trim(l_user), '^\d+$') then
            select e.id
              into l_emp_id
              from employees e
             where e.id = to_number(trim(l_user))
               and nvl(e.status,0) = 1
               and rownum = 1;
            return l_emp_id;
        end if;

        return null;
    exception
        when no_data_found then
            return null;
    end;

    -- Super Admin is defined by USER_GROUP.ID = 1 ('Super Admin') on active EMPLOYEES.USER_GRP.
    function is_super_admin(p_emp_id number default null) return varchar2 is
        l_emp_id number := coalesce(p_emp_id, g_delete_emp_id, current_emp_id);
        l_count  number;
    begin
        if l_emp_id is null then
            return 'N';
        end if;
        select count(*)
          into l_count
          from employees e
         where e.id = l_emp_id
           and nvl(e.status, 0) = 1
           and nvl(e.user_grp, 0) = 1;
        return case when l_count > 0 then 'Y' else 'N' end;
    end is_super_admin;

    procedure assert_super_admin(
        p_emp_id number   default null,
        p_action varchar2 default 'delete records') is
    begin
        if is_super_admin(p_emp_id) <> 'Y' then
            raise_application_error(-20085,
                'Access denied: Only Super Admin is allowed to ' ||
                nvl(trim(p_action), 'delete records') || '.');
        end if;
    end assert_super_admin;

    procedure begin_super_admin_delete(
        p_emp_id number   default null,
        p_action varchar2 default 'delete records') is
        l_emp_id number := coalesce(p_emp_id, g_delete_emp_id, current_emp_id);
    begin
        assert_super_admin(l_emp_id, p_action);
        g_delete_depth  := g_delete_depth + 1;
        g_delete_emp_id := l_emp_id;
    end begin_super_admin_delete;

    procedure end_super_admin_delete is
    begin
        if g_delete_depth > 1 then
            g_delete_depth := g_delete_depth - 1;
        else
            g_delete_depth  := 0;
            g_delete_emp_id := null;
        end if;
    end end_super_admin_delete;

    function is_authorized_draft_delete return varchar2 is
    begin
        if g_delete_depth > 0 and is_super_admin(g_delete_emp_id) = 'Y' then
            return 'Y';
        end if;
        return 'N';
    end is_authorized_draft_delete;

    function has_pending_workflow_task(p_document_id number, p_emp_id number default null) return varchar2 is
        l_count number;
        l_emp number := nvl(p_emp_id, current_emp_id);
    begin
        if l_emp is null then return 'N'; end if;
        select count(*) into l_count from df_task
         where document_id = p_document_id and task_type = 'WORKFLOW'
           and status = 'PENDING' and assigned_to_emp_id = l_emp;
        return case when l_count > 0 then 'Y' else 'N' end;
    end;

    function has_pending_review(p_document_id number, p_emp_id number default null) return varchar2 is
        l_count number;
        l_emp number := nvl(p_emp_id, current_emp_id);
    begin
        if l_emp is null then return 'N'; end if;
        select count(*) into l_count from df_task
         where document_id = p_document_id and task_type = 'REVIEW'
           and status = 'PENDING' and assigned_to_emp_id = l_emp;
        return case when l_count > 0 then 'Y' else 'N' end;
    end;

    function can_view_document(p_document_id number, p_emp_id number default null) return varchar2 is
        l_count number;
        l_emp number := nvl(p_emp_id, current_emp_id);
    begin
        if l_emp is null then return 'N'; end if;
        select count(*) into l_count
          from dual
         where exists (select 1 from df_document d
                        where d.document_id = p_document_id and d.creator_emp_id = l_emp)
            or exists (select 1 from df_task t
                        where t.document_id = p_document_id and t.assigned_to_emp_id = l_emp)
            or exists (select 1 from df_distribution x
                        where x.document_id = p_document_id and x.recipient_type = 'EMPLOYEE'
                          and x.recipient_emp_id = l_emp)
            or exists (select 1 from df_distribution x
                         join employees e on e.id = l_emp
                        where x.document_id = p_document_id
                          and x.recipient_type = 'DEPARTMENT'
                          and x.recipient_dept_id = e.dept_id);
        return case when l_count > 0 then 'Y' else 'N' end;
    end;
end pkg_df_security;
/

-- =============================================================================
-- BEGIN: 04_document_rule_packages.sql
-- =============================================================================
create or replace package pkg_df_document authid definer as
    procedure create_document(
        p_type_id               in number,
        p_subject               in varchar2,
        p_body_clob             in clob,
        p_creator_emp_id        in number,
        p_department_id         in number default null,
        p_unit_id               in number default null,
        p_company_id            in number default null,
        p_location_id           in number default null,
        p_department_code       in varchar2 default null,
        p_unit_code             in varchar2 default null,
        p_company_code          in varchar2 default null,
        p_location_code         in varchar2 default null,
        p_document_date         in date default trunc(sysdate),
        p_priority_code         in varchar2 default 'NORMAL',
        p_confidentiality_level in varchar2 default 'NORMAL',
        p_total_amount          in number default null,
        p_currency_code         in varchar2 default 'BDT',
        p_document_id           out number);

    procedure update_draft(
        p_document_id   in number,
        p_emp_id        in number,
        p_subject       in varchar2,
        p_body_clob     in clob,
        p_total_amount  in number,
        p_lock_version  in number);

    procedure save_purchase(
        p_document_id    in number,
        p_emp_id         in number,
        p_primary_item_id in number,
        p_purchase_type  in varchar2,
        p_total_amount   in number,
        p_currency_code  in varchar2 default 'BDT',
        p_purpose        in varchar2 default null,
        p_required_date  in date default null);

    procedure add_purchase_item(
        p_document_id in number,
        p_emp_id      in number,
        p_item_id     in number,
        p_description in varchar2,
        p_qty         in number,
        p_unit_price  in number);

    procedure delete_purchase_item(
        p_purchase_item_id in number,
        p_emp_id           in number default null);

    procedure delete_attachment(
        p_attachment_id in number,
        p_emp_id        in number default null);

    procedure delete_document(
        p_document_id in number,
        p_emp_id      in number default null);

    procedure create_version(
        p_document_id  in number,
        p_created_by   in varchar2,
        p_change_reason in varchar2 default null);

    function generate_document_no(
        p_type_id       in number,
        p_company_id    in number default null,
        p_location_id   in number default null,
        p_company_code  in varchar2 default null,
        p_location_code in varchar2 default null) return varchar2;
end pkg_df_document;
/

create or replace package body pkg_df_document as
    procedure assert_editable(p_document_id number, p_emp_id number) is
        l_creator df_document.creator_emp_id%type;
        l_status  df_document.current_status%type;
    begin
        select creator_emp_id, current_status
          into l_creator, l_status
          from df_document
         where document_id = p_document_id
         for update;
        if l_creator <> p_emp_id then
            raise_application_error(-20010, 'Only the document creator may edit this document.');
        end if;
        if l_status not in ('DRAFT','RETURNED') then
            raise_application_error(-20011, 'Only DRAFT or RETURNED documents may be edited.');
        end if;
    exception when no_data_found then
        raise_application_error(-20012, 'Document not found: ' || p_document_id);
    end;

    procedure create_document(
        p_type_id               in number,
        p_subject               in varchar2,
        p_body_clob             in clob,
        p_creator_emp_id        in number,
        p_department_id         in number default null,
        p_unit_id               in number default null,
        p_company_id            in number default null,
        p_location_id           in number default null,
        p_department_code       in varchar2 default null,
        p_unit_code             in varchar2 default null,
        p_company_code          in varchar2 default null,
        p_location_code         in varchar2 default null,
        p_document_date         in date default trunc(sysdate),
        p_priority_code         in varchar2 default 'NORMAL',
        p_confidentiality_level in varchar2 default 'NORMAL',
        p_total_amount          in number default null,
        p_currency_code         in varchar2 default 'BDT',
        p_document_id           out number) is
        l_active number;
        l_emp_department_id employees.dept_id%type;
        l_emp_unit_id employees.branch_id%type;
        l_emp_company_id employees.com_id%type;
        l_emp_location_id employees.loc_id%type;
        l_dept_id number;
        l_unit_id number;
        l_comp_id number;
        l_loc_id  number;
        l_dept_code df_document.department_code%type := trim(p_department_code);
        l_unit_code df_document.unit_code%type       := trim(p_unit_code);
        l_comp_code df_document.company_code%type    := trim(p_company_code);
        l_loc_code  df_document.location_code%type   := trim(p_location_code);
    begin
        if trim(p_subject) is null or p_creator_emp_id is null then
            raise_application_error(-20013, 'Subject and creator employee are required.');
        end if;
        begin
            select e.dept_id, e.branch_id, e.com_id, e.loc_id
              into l_emp_department_id, l_emp_unit_id, l_emp_company_id, l_emp_location_id
              from employees e
             where e.id = p_creator_emp_id
               and nvl(e.status, 0) = 1;
        exception when no_data_found then
            raise_application_error(-20009, 'Creator employee is missing or inactive: ' || p_creator_emp_id);
        when too_many_rows then
            raise_application_error(-20008, 'Duplicate active EMPLOYEES.ID: ' || p_creator_emp_id);
        end;
        select count(*) into l_active from df_document_type
         where type_id = p_type_id and active_yn = 'Y';
        if l_active = 0 then
            raise_application_error(-20014, 'Document type is missing or inactive.');
        end if;

        l_dept_id := nvl(p_department_id, l_emp_department_id);
        l_unit_id := nvl(p_unit_id, l_emp_unit_id);
        l_comp_id := nvl(p_company_id, l_emp_company_id);
        l_loc_id  := nvl(p_location_id, l_emp_location_id);

        -- Auto-populate readable org code snapshots from HR master tables when omitted
        if l_comp_id is not null and l_comp_code is null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30)
                  into l_comp_code
                  from company
                 where id = l_comp_id;
            exception when no_data_found then null;
            end;
        end if;
        if l_unit_id is not null and l_unit_code is null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30)
                  into l_unit_code
                  from branch_depo
                 where id = l_unit_id;
            exception when no_data_found then null;
            end;
        end if;
        if l_loc_id is not null and l_loc_code is null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30)
                  into l_loc_code
                  from branch_depo
                 where id = l_loc_id;
            exception when no_data_found then null;
            end;
        end if;
        if l_dept_id is not null and l_dept_code is null then
            begin
                select substr(trim(dept_name), 1, 200)
                  into l_dept_code
                  from departments
                 where id = l_dept_id;
            exception when no_data_found then null;
            end;
        end if;

        insert into df_document(
            type_id, subject, body_clob, creator_emp_id,
            department_id, department_code, unit_id, unit_code,
            company_id, company_code, location_id, location_code,
            document_date, priority_code,
            confidentiality_level, total_amount, currency_code)
        values (
            p_type_id, trim(p_subject), p_body_clob, p_creator_emp_id,
            l_dept_id, l_dept_code,
            l_unit_id, l_unit_code,
            l_comp_id, l_comp_code,
            l_loc_id, l_loc_code,
            nvl(p_document_date, trunc(sysdate)), upper(trim(p_priority_code)),
            upper(trim(p_confidentiality_level)), p_total_amount, upper(trim(p_currency_code)))
        returning document_id into p_document_id;

        pkg_df_history.log_action(p_document_id, 'CREATED', p_creator_emp_id,
            p_to_status => 'DRAFT');
    end create_document;

    procedure update_draft(
        p_document_id   in number,
        p_emp_id        in number,
        p_subject       in varchar2,
        p_body_clob     in clob,
        p_total_amount  in number,
        p_lock_version  in number) is
        l_status df_document.current_status%type;
    begin
        assert_editable(p_document_id, p_emp_id);
        select current_status into l_status
          from df_document where document_id = p_document_id;
        update df_document
           set subject = trim(p_subject), body_clob = p_body_clob,
               total_amount = p_total_amount
         where document_id = p_document_id
           and lock_version = p_lock_version;
        if sql%rowcount = 0 then
            raise_application_error(-20015, 'Document was changed by another user. Reload and retry.');
        end if;
        pkg_df_history.log_action(p_document_id, 'UPDATED', p_emp_id,
            p_from_status => l_status, p_to_status => l_status);
    end update_draft;

    procedure save_purchase(
        p_document_id     in number,
        p_emp_id          in number,
        p_primary_item_id in number,
        p_purchase_type   in varchar2,
        p_total_amount    in number,
        p_currency_code   in varchar2 default 'BDT',
        p_purpose         in varchar2 default null,
        p_required_date   in date default null) is
        l_purchase_yn varchar2(1);
    begin
        assert_editable(p_document_id, p_emp_id);
        select dt.is_purchase_yn into l_purchase_yn
          from df_document d join df_document_type dt on dt.type_id = d.type_id
         where d.document_id = p_document_id;
        if l_purchase_yn <> 'Y' then
            raise_application_error(-20016, 'Purchase details are allowed only for purchase document types.');
        end if;
        if p_primary_item_id is null or p_total_amount is null or p_total_amount < 0 then
            raise_application_error(-20017, 'Primary item and non-negative amount are required.');
        end if;

        merge into df_purchase p
        using (select p_document_id document_id from dual) s
           on (p.document_id = s.document_id)
        when matched then update set
            p.primary_item_id = p_primary_item_id,
            p.purchase_type = p_purchase_type,
            p.total_amount = p_total_amount,
            p.currency_code = upper(trim(p_currency_code)),
            p.purpose = p_purpose,
            p.required_date = p_required_date
        when not matched then insert (
            document_id, primary_item_id, purchase_type, total_amount,
            currency_code, purpose, required_date)
        values (p_document_id, p_primary_item_id, p_purchase_type, p_total_amount,
            upper(trim(p_currency_code)), p_purpose, p_required_date);

        update df_document set total_amount = p_total_amount,
            currency_code = upper(trim(p_currency_code))
         where document_id = p_document_id;
    end save_purchase;

    procedure add_purchase_item(
        p_document_id in number,
        p_emp_id      in number,
        p_item_id     in number,
        p_description in varchar2,
        p_qty         in number,
        p_unit_price  in number) is
    begin
        assert_editable(p_document_id, p_emp_id);
        insert into df_purchase_item(document_id, item_id, description, qty, unit_price)
        values (p_document_id, p_item_id, p_description, p_qty, p_unit_price);
    end add_purchase_item;

    procedure assert_draft_no_transaction(p_document_id in number) is
        l_doc    df_document%rowtype;
        l_cnt    number;
    begin
        begin
            select *
              into l_doc
              from df_document
             where document_id = p_document_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20012, 'Document not found: ' || p_document_id);
        end;

        if l_doc.current_status <> 'DRAFT'
           or l_doc.document_no is not null
           or l_doc.submitted_at is not null
           or l_doc.approved_at is not null
           or l_doc.closed_at is not null
           or l_doc.current_route_id is not null then
            raise_application_error(-20086,
                'Cannot delete document #' || p_document_id ||
                ' because workflow transaction(s) have already occurred (status: ' ||
                l_doc.current_status || '). Use CANCELLED status instead.');
        end if;

        select (select count(*) from df_document_route where document_id = p_document_id) +
               (select count(*) from df_task where document_id = p_document_id) +
               (select count(*) from df_document_version where document_id = p_document_id) +
               (select count(*) from df_distribution where document_id = p_document_id) +
               (select count(*) from df_action_history
                 where document_id = p_document_id
                   and upper(action_type) not in ('CREATED', 'UPDATED'))
          into l_cnt
          from dual;

        if l_cnt > 0 then
            raise_application_error(-20086,
                'Cannot delete document #' || p_document_id ||
                ' because route, task, version, distribution, or workflow history transaction(s) already exist.');
        end if;
    end assert_draft_no_transaction;

    procedure delete_purchase_item(
        p_purchase_item_id in number,
        p_emp_id           in number default null) is
        l_doc_id number;
        l_started boolean := false;
    begin
        savepoint sp_del_pur_item;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete purchase line items');
        l_started := true;

        begin
            select document_id
              into l_doc_id
              from df_purchase_item
             where purchase_item_id = p_purchase_item_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20087, 'Purchase item line not found: ' || p_purchase_item_id);
        end;

        assert_draft_no_transaction(l_doc_id);

        delete from df_purchase_item
         where purchase_item_id = p_purchase_item_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_del_pur_item;
            raise;
    end delete_purchase_item;

    procedure delete_attachment(
        p_attachment_id in number,
        p_emp_id        in number default null) is
        l_doc_id  number;
        l_started boolean := false;
    begin
        savepoint sp_del_attachment;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete document attachments');
        l_started := true;

        begin
            select document_id
              into l_doc_id
              from df_document_attachment
             where attachment_id = p_attachment_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20088, 'Document attachment not found: ' || p_attachment_id);
        end;

        assert_draft_no_transaction(l_doc_id);

        delete from df_document_attachment
         where attachment_id = p_attachment_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_del_attachment;
            raise;
    end delete_attachment;

    procedure delete_document(
        p_document_id in number,
        p_emp_id      in number default null) is
        l_started boolean := false;
    begin
        savepoint sp_del_document;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete draft documents');
        l_started := true;

        assert_draft_no_transaction(p_document_id);

        delete from df_purchase_item where document_id = p_document_id;
        delete from df_purchase where document_id = p_document_id;
        delete from df_document_attachment where document_id = p_document_id;
        delete from df_action_history where document_id = p_document_id;
        delete from df_document where document_id = p_document_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_del_document;
            raise;
    end delete_document;

    procedure create_version(
        p_document_id  in number,
        p_created_by   in varchar2,
        p_change_reason in varchar2 default null) is
    begin
        insert into df_document_version(
            document_id, version_no, subject, body_clob, total_amount,
            change_reason, created_by)
        select document_id, version_no, subject, body_clob, total_amount,
               p_change_reason, p_created_by
          from df_document
         where document_id = p_document_id;
    exception when dup_val_on_index then
        raise_application_error(-20018, 'This document version already has a snapshot.');
    end create_version;

    function generate_document_no(
        p_type_id       in number,
        p_company_id    in number default null,
        p_location_id   in number default null,
        p_company_code  in varchar2 default null,
        p_location_code in varchar2 default null) return varchar2 is
        l_format_id    df_number_format.number_format_id%type;
        l_prefix       df_number_format.prefix%type;
        l_reset_type   df_number_format.reset_type%type;
        l_mask         df_number_format.format_mask%type;
        l_width        df_number_format.sequence_width%type;
        l_last_period  df_number_format.last_period%type;
        l_comp_code    df_number_format.company_code%type;
        l_loc_code     df_number_format.location_code%type;
        l_active_yn    df_number_format.active_yn%type;
        l_comp_token   varchar2(40);
        l_loc_token    varchar2(40);
        l_eff_comp_cd  varchar2(30) := upper(trim(p_company_code));
        l_eff_loc_cd   varchar2(30) := upper(trim(p_location_code));
        l_period       varchar2(12);
        l_next         number;
        l_result       varchar2(200);
        l_tpl_id       number;
    begin
        -- Resolve canonical codes from COMPANY and BRANCH_DEPO when omitted
        if l_eff_comp_cd is null and p_company_id is not null then
            begin
                select upper(substr(nvl(trim(code), trim(name)), 1, 30))
                  into l_eff_comp_cd
                  from company
                 where id = p_company_id;
            exception when no_data_found then null;
            end;
        end if;
        if l_eff_loc_cd is null and p_location_id is not null then
            begin
                select upper(substr(nvl(trim(code), trim(name)), 1, 30))
                  into l_eff_loc_cd
                  from branch_depo
                 where id = p_location_id;
            exception when no_data_found then null;
            end;
        end if;

        -- Try exact (type_id, company_id, location_id) counter first.
        begin
            select number_format_id, prefix, reset_type, format_mask,
                   sequence_width, last_period, last_number,
                   company_code, location_code, active_yn
              into l_format_id, l_prefix, l_reset_type, l_mask,
                   l_width, l_last_period, l_next,
                   l_comp_code, l_loc_code, l_active_yn
              from df_number_format
             where type_id = p_type_id
               and nvl(company_id, -1) = nvl(p_company_id, -1)
               and nvl(location_id, -1) = nvl(p_location_id, -1)
             for update;
            if l_active_yn <> 'Y' then
                raise_application_error(-20019,
                    'Number format for document type ' || p_type_id ||
                    ', company ' || nvl(to_char(p_company_id), 'ALL') ||
                    ', location ' || nvl(to_char(p_location_id), 'ALL') || ' is inactive.');
            end if;
        exception
            when no_data_found then
                -- Lock closest active template row to avoid duplicate-creation race,
                -- then auto-provision an independent counter for this Company + Location.
                select number_format_id
                  into l_tpl_id
                  from (
                        select number_format_id,
                               (case when company_id is not null then 2 else 0 end +
                                case when location_id is not null then 1 else 0 end) spec
                          from df_number_format
                         where type_id = p_type_id
                           and active_yn = 'Y'
                           and (company_id is null or company_id = p_company_id)
                           and (location_id is null or location_id = p_location_id)
                         order by spec desc, number_format_id
                       )
                 where rownum = 1;

                select prefix, reset_type, format_mask, sequence_width
                  into l_prefix, l_reset_type, l_mask, l_width
                  from df_number_format
                 where number_format_id = l_tpl_id
                 for update;

                -- Re-check exact scope after taking template lock.
                begin
                    select number_format_id, prefix, reset_type, format_mask,
                           sequence_width, last_period, last_number,
                           company_code, location_code
                      into l_format_id, l_prefix, l_reset_type, l_mask,
                           l_width, l_last_period, l_next,
                           l_comp_code, l_loc_code
                      from df_number_format
                     where type_id = p_type_id
                       and nvl(company_id, -1) = nvl(p_company_id, -1)
                       and nvl(location_id, -1) = nvl(p_location_id, -1)
                       and active_yn = 'Y'
                     for update;
                exception
                    when no_data_found then
                        -- Ensure scoped counters include company/location tokens so
                        -- separate Company+Location serials never collide on DF_DOCUMENT_U1.
                        if (p_company_id is not null or p_location_id is not null)
                           and instr(l_mask, '{COMP}') = 0
                           and instr(l_mask, '{LOC}') = 0 then
                            l_mask := '{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}';
                        end if;

                        insert into df_number_format(
                            type_id, company_id, company_code, location_id, location_code,
                            prefix, reset_type, format_mask, sequence_width,
                            last_period, last_number, active_yn)
                        values (
                            p_type_id, p_company_id, l_eff_comp_cd,
                            p_location_id, l_eff_loc_cd,
                            l_prefix, l_reset_type, l_mask, l_width,
                            null, 0, 'Y')
                        returning number_format_id, last_period, last_number,
                                  company_code, location_code
                             into l_format_id, l_last_period, l_next,
                                  l_comp_code, l_loc_code;
                end;
        end;

        l_period := case l_reset_type
            when 'MONTHLY' then to_char(sysdate, 'YYYYMM')
            when 'YEARLY' then to_char(sysdate, 'YYYY')
            else 'ALL' end;
        if l_last_period is null or l_last_period <> l_period then
            l_next := 1;
        else
            l_next := l_next + 1;
        end if;

        update df_number_format
           set last_period = l_period,
               last_number = l_next,
               company_code = nvl(company_code, l_eff_comp_cd),
               location_code = nvl(location_code, l_eff_loc_cd)
         where number_format_id = l_format_id;

        l_comp_token := coalesce(
            upper(trim(l_comp_code)),
            l_eff_comp_cd,
            case when p_company_id is not null then 'C' || to_char(p_company_id) end);
        l_loc_token := coalesce(
            upper(trim(l_loc_code)),
            l_eff_loc_cd,
            case when p_location_id is not null then 'L' || to_char(p_location_id) end);

        l_result := replace(l_mask, '{PREFIX}', l_prefix);
        l_result := replace(l_result, '{COMP}', nvl(l_comp_token, ''));
        l_result := replace(l_result, '{LOC}', nvl(l_loc_token, ''));
        l_result := replace(l_result, '{YYYYMM}', to_char(sysdate, 'YYYYMM'));
        l_result := replace(l_result, '{YYYY}', to_char(sysdate, 'YYYY'));
        l_result := replace(l_result, '{SEQ}', lpad(l_next, l_width, '0'));
        l_result := regexp_replace(l_result, '-{2,}', '-');
        l_result := trim(both '-' from l_result);
        return l_result;
    exception when no_data_found then
        raise_application_error(-20019, 'No active number format for document type ' || p_type_id || '.');
    end generate_document_no;
end pkg_df_document;
/

create or replace package pkg_df_rule authid definer as
    function find_workflow(p_document_id in number) return number;
    function find_approval_rule(p_document_id in number, p_workflow_id in number) return number;
    function step_applies(p_step_id in number, p_document_id in number) return varchar2;
    procedure build_route(p_document_id in number, p_workflow_id in number);
end pkg_df_rule;
/

create or replace package body pkg_df_rule as
    function find_workflow(p_document_id in number) return number is
        l_workflow_id number;
    begin
        select workflow_id into l_workflow_id
          from (
                select w.workflow_id,
                       (case when w.company_id is not null then 1 else 0 end +
                        case when w.unit_id is not null then 1 else 0 end +
                        case when w.location_id is not null then 1 else 0 end +
                        case when w.department_id is not null then 1 else 0 end) specificity,
                       w.priority_no, w.version_no
                  from df_workflow w
                  join df_document d on d.document_id = p_document_id
                 where w.type_id = d.type_id and w.active_yn = 'Y'
                   and trunc(sysdate) between w.effective_from and nvl(w.effective_to, date '2999-12-31')
                   and (w.company_id is null or w.company_id = d.company_id)
                   and (w.unit_id is null or w.unit_id = d.unit_id)
                   and (w.location_id is null or w.location_id = d.location_id)
                   and (w.department_id is null or w.department_id = d.department_id)
                 order by specificity desc, w.priority_no, w.version_no desc, w.workflow_id
               ) where rownum = 1;
        return l_workflow_id;
    exception when no_data_found then
        raise_application_error(-20020, 'No active workflow matches document ' || p_document_id || '.');
    end find_workflow;

    function find_approval_rule(p_document_id in number, p_workflow_id in number) return number is
        l_rule_id number;
    begin
        select rule_id into l_rule_id
          from (
                select r.rule_id,
                       (case when r.item_id is not null then 16 else 0 end +
                        case when r.item_category_id is not null then 8 else 0 end +
                        case when r.company_id is not null then 4 else 0 end +
                        case when r.location_id is not null then 2 else 0 end +
                        case when r.unit_id is not null then 1 else 0 end) specificity,
                       r.priority_no
                  from df_approval_rule r
                  join df_document d on d.document_id = p_document_id
                  left join df_purchase p on p.document_id = d.document_id
                  left join df_item i on i.item_id = p.primary_item_id
                 where r.workflow_id = p_workflow_id and r.active_yn = 'Y'
                   and trunc(sysdate) between r.effective_from and nvl(r.effective_to, date '2999-12-31')
                   and nvl(d.total_amount,0) between r.min_amount and nvl(r.max_amount, 1e125)
                   and (r.company_id is null or r.company_id = d.company_id)
                   and (r.unit_id is null or r.unit_id = d.unit_id)
                   and (r.location_id is null or r.location_id = d.location_id)
                   and (r.item_id is null or r.item_id = p.primary_item_id)
                   and (r.item_category_id is null or r.item_category_id = i.category_id)
                 order by specificity desc, r.priority_no, r.rule_id
               ) where rownum = 1;
        return l_rule_id;
    exception when no_data_found then
        return null;
    end find_approval_rule;

    function step_applies(p_step_id in number, p_document_id in number) return varchar2 is
        l_actual varchar2(4000);
        l_num_actual number;
        l_match boolean;
    begin
        for c in (select * from df_workflow_condition
                   where step_id = p_step_id and active_yn = 'Y'
                   order by condition_no) loop
            select case c.field_name
                     when 'TYPE_ID' then to_char(d.type_id)
                     when 'COMPANY_ID' then to_char(d.company_id)
                     when 'UNIT_ID' then to_char(d.unit_id)
                     when 'LOCATION_ID' then to_char(d.location_id)
                     when 'DEPARTMENT_ID' then to_char(d.department_id)
                     when 'COMPANY_CODE' then d.company_code
                     when 'UNIT_CODE' then d.unit_code
                     when 'LOCATION_CODE' then d.location_code
                     when 'DEPARTMENT_CODE' then d.department_code
                     when 'TOTAL_AMOUNT' then to_char(nvl(d.total_amount,0),'TM9','NLS_NUMERIC_CHARACTERS=''.,''')
                     when 'ITEM_ID' then to_char(p.primary_item_id)
                   end
              into l_actual
              from df_document d left join df_purchase p on p.document_id = d.document_id
             where d.document_id = p_document_id;

            l_match := false;
            if c.field_name in ('TYPE_ID','COMPANY_ID','UNIT_ID','LOCATION_ID',
                                'DEPARTMENT_ID','TOTAL_AMOUNT','ITEM_ID')
               and c.operator_code <> 'IN' then
                l_num_actual := to_number(nvl(l_actual,'0'));
                if c.operator_code = '=' then l_match := l_num_actual = to_number(c.value1);
                elsif c.operator_code = '<>' then l_match := l_num_actual <> to_number(c.value1);
                elsif c.operator_code = '>' then l_match := l_num_actual > to_number(c.value1);
                elsif c.operator_code = '>=' then l_match := l_num_actual >= to_number(c.value1);
                elsif c.operator_code = '<' then l_match := l_num_actual < to_number(c.value1);
                elsif c.operator_code = '<=' then l_match := l_num_actual <= to_number(c.value1);
                elsif c.operator_code = 'BETWEEN' then
                    l_match := l_num_actual between to_number(c.value1) and to_number(c.value2);
                end if;
            elsif c.operator_code = 'IN' then
                l_match := instr(',' || upper(replace(c.value1,' ','')) || ',',
                                 ',' || upper(replace(nvl(l_actual,''),' ','')) || ',') > 0;
            else
                if c.operator_code = '=' then
                    l_match := upper(nvl(l_actual,chr(0))) = upper(nvl(c.value1,chr(0)));
                elsif c.operator_code = '<>' then
                    l_match := upper(nvl(l_actual,chr(0))) <> upper(nvl(c.value1,chr(0)));
                end if;
            end if;
            if not l_match then return 'N'; end if;
        end loop;
        return 'Y';
    end step_applies;

    procedure insert_route(
        p_document_id number, p_route_version_no number, p_step_no number,
        p_source_type varchar2, p_source_id number, p_step_name varchar2,
        p_step_type varchar2, p_action_required varchar2, p_actor_type varchar2,
        p_actor_id varchar2, p_can_review varchar2, p_can_return varchar2,
        p_can_reject varchar2) is
        l_emp_id number;
        l_role_id number;
        l_delegated_from number;
        l_creator number;
        l_exists number;
    begin
        l_emp_id := pkg_df_actor.resolve_actor(p_actor_type, p_actor_id,
            p_document_id, l_role_id, l_delegated_from);
        select creator_emp_id into l_creator from df_document where document_id = p_document_id;

        -- Preserve legacy behavior: creator cannot approve their own document.
        if l_emp_id = l_creator then return; end if;
        select count(*) into l_exists from df_document_route
         where document_id = p_document_id
           and route_version_no = p_route_version_no
           and assigned_emp_id = l_emp_id;
        if l_exists > 0 then return; end if;

        insert into df_document_route(
            document_id, route_version_no, step_no, source_type, source_id,
            step_name, step_type, action_required, assigned_emp_id,
            assigned_role_id, delegated_from_emp_id,
            can_review_yn, can_return_yn, can_reject_yn)
        values (p_document_id, p_route_version_no, p_step_no, p_source_type, p_source_id,
            p_step_name, p_step_type, p_action_required, l_emp_id, l_role_id,
            l_delegated_from, p_can_review, p_can_return, p_can_reject);
    end insert_route;

    procedure build_route(p_document_id in number, p_workflow_id in number) is
        l_count number;
        l_rule_id number;
        l_amount number;
        l_version_no number;
    begin
        select nvl(total_amount,0), nvl(version_no, 1)
          into l_amount, l_version_no
          from df_document where document_id = p_document_id;

        select count(*) into l_count
          from df_document_route
         where document_id = p_document_id
           and route_version_no = l_version_no;
        if l_count > 0 then
            raise_application_error(-20021,
                'Route snapshot already exists for document ' || p_document_id ||
                ' version ' || l_version_no || '.');
        end if;

        for s in (select * from df_workflow_step
                   where workflow_id = p_workflow_id and active_yn = 'Y'
                   order by step_no) loop
            if step_applies(s.step_id, p_document_id) = 'Y' then
                insert_route(p_document_id, l_version_no, s.step_no, 'WORKFLOW_STEP', s.step_id,
                    s.step_name, s.step_type, s.action_required, s.actor_type,
                    case when s.actor_type = 'EMPLOYEE' then coalesce(to_char(s.actor_emp_id), s.actor_id) else s.actor_id end,
                    s.can_review_yn, s.can_return_yn, s.can_reject_yn);
            end if;
        end loop;

        l_rule_id := find_approval_rule(p_document_id, p_workflow_id);
        if l_rule_id is not null then
            for s in (select * from df_approval_rule_step
                       where rule_id = l_rule_id and active_yn = 'Y'
                       order by step_no) loop
                insert_route(p_document_id, l_version_no, s.step_no, 'APPROVAL_RULE', s.rule_step_id,
                    s.step_name, 'APPROVAL', s.action_required, s.actor_type,
                    case when s.actor_type = 'EMPLOYEE' then coalesce(to_char(s.actor_emp_id), s.actor_id) else s.actor_id end,
                    s.can_review_yn, s.can_return_yn, s.can_reject_yn);
                exit when s.approval_limit is null or l_amount <= s.approval_limit;
            end loop;
        end if;

        select count(*) into l_count
          from df_document_route
         where document_id = p_document_id
           and route_version_no = l_version_no;
        if l_count = 0 then
            raise_application_error(-20022, 'Workflow resolved to an empty route. Check actors and conditions.');
        end if;

        update df_document_route
           set is_final_yn = 'Y', step_type = 'FINAL_APPROVAL', action_required = 'APPROVE'
         where route_id = (select route_id from (
                select route_id from df_document_route
                 where document_id = p_document_id
                   and route_version_no = l_version_no
                 order by step_no desc) where rownum = 1);
    end build_route;
end pkg_df_rule;
/

-- =============================================================================
-- BEGIN: 05_workflow_package.sql
-- =============================================================================
create or replace package pkg_df_workflow authid definer as
    procedure submit_document(
        p_document_id in number,
        p_emp_id      in number,
        p_comments    in varchar2 default null);

    procedure forward_document(
        p_document_id in number,
        p_emp_id      in number,
        p_comments    in varchar2 default null);

    procedure recommend_document(
        p_document_id in number,
        p_emp_id      in number,
        p_comments    in varchar2);

    procedure approve_document(
        p_document_id in number,
        p_emp_id      in number,
        p_comments    in varchar2 default null);

    procedure return_document(
        p_document_id      in number,
        p_emp_id           in number,
        p_return_mode      in varchar2,
        p_return_route_id  in number default null,
        p_comments         in varchar2);

    procedure resubmit_document(
        p_document_id in number,
        p_emp_id      in number,
        p_comments    in varchar2);

    procedure reject_document(
        p_document_id in number,
        p_emp_id      in number,
        p_comments    in varchar2);

    procedure cancel_document(
        p_document_id in number,
        p_emp_id      in number,
        p_comments    in varchar2);
end pkg_df_workflow;
/

create or replace package body pkg_df_workflow as
    procedure activate_route(
        p_document_id number,
        p_route_id number,
        p_assigned_by number,
        p_document_status varchar2 default 'IN_PROCESS') is
        l_emp_id number;
        l_task_id number;
    begin
        update df_document_route
           set status = 'ACTIVE', started_at = systimestamp, completed_at = null
         where route_id = p_route_id and document_id = p_document_id
           and status in ('WAITING','RETURNED');
        if sql%rowcount <> 1 then
            raise_application_error(-20030, 'The target route is not available for activation.');
        end if;
        select assigned_emp_id into l_emp_id from df_document_route where route_id = p_route_id;
        insert into df_task(document_id, route_id, task_type, assigned_to_emp_id, assigned_by_emp_id)
        values (p_document_id, p_route_id, 'WORKFLOW', l_emp_id, p_assigned_by)
        returning task_id into l_task_id;
        update df_document
           set current_status = p_document_status,
               current_route_id = p_route_id,
               current_assignee_emp_id = l_emp_id
         where document_id = p_document_id;
    end activate_route;

    procedure submit_document(
        p_document_id in number,
        p_emp_id      in number,
        p_comments    in varchar2 default null) is
        l_creator number;
        l_status varchar2(20);
        l_type_id number;
        l_company_id number;
        l_location_id number;
        l_company_code varchar2(30);
        l_location_code varchar2(30);
        l_version_no number;
        l_purchase_yn varchar2(1);
        l_workflow_id number;
        l_route_id number;
        l_assignee number;
        l_count number;
        l_document_no varchar2(60);
    begin
        select d.creator_emp_id, d.current_status, d.type_id,
               d.company_id, d.location_id, d.company_code, d.location_code,
               d.version_no, dt.is_purchase_yn
          into l_creator, l_status, l_type_id,
               l_company_id, l_location_id, l_company_code, l_location_code,
               l_version_no, l_purchase_yn
          from df_document d join df_document_type dt on dt.type_id = d.type_id
         where d.document_id = p_document_id
         for update of d.current_status;
        if l_status <> 'DRAFT' then
            raise_application_error(-20031, 'Only a DRAFT document may be submitted.');
        end if;
        if l_creator <> p_emp_id then
            raise_application_error(-20032, 'Only the creator may submit this document.');
        end if;
        if l_purchase_yn = 'Y' then
            select count(*) into l_count from df_purchase where document_id = p_document_id;
            if l_count = 0 then
                raise_application_error(-20033, 'Purchase details and primary item are required before submission.');
            end if;
        end if;

        l_workflow_id := pkg_df_rule.find_workflow(p_document_id);
        l_document_no := pkg_df_document.generate_document_no(
            p_type_id => l_type_id,
            p_company_id => l_company_id,
            p_location_id => l_location_id,
            p_company_code => l_company_code,
            p_location_code => l_location_code);
        update df_document
           set document_no = l_document_no, workflow_id = l_workflow_id,
               current_status = 'SUBMITTED', submitted_at = systimestamp
         where document_id = p_document_id;

        pkg_df_document.create_version(p_document_id,
            coalesce(sys_context('APEX$SESSION','APP_USER'), to_char(p_emp_id)),
            'Initial submission');
        pkg_df_rule.build_route(p_document_id, l_workflow_id);
        select route_id, assigned_emp_id into l_route_id, l_assignee
          from (select route_id, assigned_emp_id from df_document_route
                 where document_id = p_document_id
                   and route_version_no = l_version_no
                 order by step_no)
         where rownum = 1;
        activate_route(p_document_id, l_route_id, p_emp_id);
        pkg_df_history.log_action(p_document_id, 'SUBMITTED', p_emp_id, l_assignee,
            p_route_id => l_route_id, p_from_status => 'DRAFT',
            p_to_status => 'IN_PROCESS', p_comments => p_comments);
    exception when no_data_found then
        raise_application_error(-20034, 'Document not found: ' || p_document_id);
    end submit_document;

    procedure complete_step(
        p_document_id number,
        p_emp_id number,
        p_action varchar2,
        p_comments varchar2) is
        l_task_id number;
        l_route_id number;
        l_route_version number;
        l_step_no number;
        l_required varchar2(20);
        l_is_final varchar2(1);
        l_old_status varchar2(20);
        l_next_route_id number;
        l_next_emp number;
        l_action varchar2(30) := upper(trim(p_action));
        l_expected varchar2(30);
    begin
        select t.task_id, t.route_id, r.route_version_no, r.step_no, r.action_required,
               r.is_final_yn, d.current_status
          into l_task_id, l_route_id, l_route_version, l_step_no, l_required,
               l_is_final, l_old_status
          from df_task t
          join df_document_route r on r.route_id = t.route_id
          join df_document d on d.document_id = t.document_id
         where t.document_id = p_document_id
           and t.task_type = 'WORKFLOW'
           and t.status = 'PENDING'
           and t.assigned_to_emp_id = p_emp_id
         for update of t.status;

        l_expected := case l_required
            when 'FORWARD' then 'FORWARDED'
            when 'RECOMMEND' then 'RECOMMENDED'
            when 'APPROVE' then 'APPROVED' end;
        if l_action <> l_expected then
            raise_application_error(-20035,
                'This step requires ' || l_required || ', not ' || l_action || '.');
        end if;
        if l_is_final = 'Y' and l_action <> 'APPROVED' then
            raise_application_error(-20036, 'The final route step must be approved.');
        end if;

        update df_task set status = 'COMPLETED', completed_at = systimestamp,
               completion_comments = p_comments
         where task_id = l_task_id;
        update df_document_route set status = 'COMPLETED', completed_at = systimestamp
         where route_id = l_route_id;

        if l_is_final = 'Y' then
            update df_document
               set current_status = 'APPROVED', current_route_id = null,
                   current_assignee_emp_id = null, approved_at = systimestamp
             where document_id = p_document_id;
            pkg_df_history.log_action(p_document_id, 'APPROVED', p_emp_id,
                p_route_id => l_route_id, p_task_id => l_task_id,
                p_from_status => l_old_status, p_to_status => 'APPROVED',
                p_comments => p_comments);
            return;
        end if;

        begin
            select route_id, assigned_emp_id into l_next_route_id, l_next_emp
              from (select route_id, assigned_emp_id from df_document_route
                     where document_id = p_document_id
                       and route_version_no = l_route_version
                       and step_no > l_step_no
                       and status = 'WAITING' order by step_no)
             where rownum = 1;
        exception when no_data_found then
            raise_application_error(-20037, 'No next route exists, but current step is not final.');
        end;

        activate_route(p_document_id, l_next_route_id, p_emp_id);
        pkg_df_history.log_action(p_document_id, l_action, p_emp_id, l_next_emp,
            p_route_id => l_route_id, p_task_id => l_task_id,
            p_from_status => l_old_status, p_to_status => 'IN_PROCESS',
            p_comments => p_comments);
    exception when no_data_found then
        raise_application_error(-20038, 'No pending task belongs to this employee. It may already be processed.');
    end complete_step;

    procedure forward_document(
        p_document_id in number, p_emp_id in number,
        p_comments in varchar2 default null) is
    begin
        complete_step(p_document_id, p_emp_id, 'FORWARDED', p_comments);
    end;

    procedure recommend_document(
        p_document_id in number, p_emp_id in number, p_comments in varchar2) is
    begin
        if trim(p_comments) is null then
            raise_application_error(-20039, 'Recommendation comments are required.');
        end if;
        complete_step(p_document_id, p_emp_id, 'RECOMMENDED', p_comments);
    end;

    procedure approve_document(
        p_document_id in number, p_emp_id in number,
        p_comments in varchar2 default null) is
    begin
        complete_step(p_document_id, p_emp_id, 'APPROVED', p_comments);
    end;

    procedure return_document(
        p_document_id      in number,
        p_emp_id           in number,
        p_return_mode      in varchar2,
        p_return_route_id  in number default null,
        p_comments         in varchar2) is
        l_task_id number;
        l_current_route number;
        l_route_version number;
        l_current_step number;
        l_can_return varchar2(1);
        l_old_status varchar2(20);
        l_creator number;
        l_target_route number;
        l_target_step number;
        l_target_emp number;
        l_mode varchar2(20) := upper(trim(p_return_mode));
    begin
        if trim(p_comments) is null then
            raise_application_error(-20040, 'Return reason is required.');
        end if;
        select t.task_id, r.route_id, r.route_version_no, r.step_no,
               r.can_return_yn, d.current_status, d.creator_emp_id
          into l_task_id, l_current_route, l_route_version, l_current_step,
               l_can_return, l_old_status, l_creator
          from df_task t join df_document_route r on r.route_id = t.route_id
          join df_document d on d.document_id = t.document_id
         where t.document_id = p_document_id and t.task_type = 'WORKFLOW'
           and t.status = 'PENDING'
           and t.assigned_to_emp_id = p_emp_id
         for update of t.status;
        if l_can_return <> 'Y' then
            raise_application_error(-20041, 'Return is not allowed at this route step.');
        end if;

        update df_task set status = 'RETURNED', completed_at = systimestamp,
               completion_comments = p_comments where task_id = l_task_id;
        update df_document_route set status = 'RETURNED', completed_at = systimestamp
         where route_id = l_current_route;

        if l_mode = 'CREATOR' then
            update df_document set current_status = 'RETURNED', current_route_id = null,
                   current_assignee_emp_id = l_creator where document_id = p_document_id;
            pkg_df_history.log_action(p_document_id, 'RETURNED', p_emp_id, l_creator,
                p_route_id => l_current_route, p_task_id => l_task_id,
                p_from_status => l_old_status, p_to_status => 'RETURNED',
                p_comments => p_comments);
            return;
        elsif l_mode = 'PREVIOUS' then
            select route_id, step_no, assigned_emp_id
              into l_target_route, l_target_step, l_target_emp
              from (select route_id, step_no, assigned_emp_id from df_document_route
                     where document_id = p_document_id
                       and route_version_no = l_route_version
                       and step_no < l_current_step
                     order by step_no desc) where rownum = 1;
        elsif l_mode = 'SPECIFIC' then
            select route_id, step_no, assigned_emp_id
              into l_target_route, l_target_step, l_target_emp
              from df_document_route
             where document_id = p_document_id
               and route_version_no = l_route_version
               and route_id = p_return_route_id
               and step_no < l_current_step;
        else
            raise_application_error(-20042, 'Return mode must be PREVIOUS, CREATOR, or SPECIFIC.');
        end if;

        update df_document_route set status = 'WAITING', started_at = null, completed_at = null
         where document_id = p_document_id
           and route_version_no = l_route_version
           and step_no >= l_target_step;
        activate_route(p_document_id, l_target_route, p_emp_id, 'RETURNED');
        pkg_df_history.log_action(p_document_id, 'RETURNED', p_emp_id, l_target_emp,
            p_route_id => l_current_route, p_task_id => l_task_id,
            p_from_status => l_old_status, p_to_status => 'RETURNED',
            p_comments => p_comments);
    exception when no_data_found then
        raise_application_error(-20043, 'No valid pending task or earlier return target was found.');
    end return_document;

    procedure resubmit_document(
        p_document_id in number,
        p_emp_id      in number,
        p_comments    in varchar2) is
        l_creator number;
        l_status varchar2(20);
        l_current_route number;
        l_new_version number;
        l_workflow_id number;
        l_first_route number;
        l_first_emp number;
    begin
        if trim(p_comments) is null then
            raise_application_error(-20044, 'Resubmission change reason is required.');
        end if;
        select creator_emp_id, current_status, current_route_id, version_no + 1
          into l_creator, l_status, l_current_route, l_new_version
          from df_document where document_id = p_document_id for update;
        if l_creator <> p_emp_id or l_status <> 'RETURNED'
           or l_current_route is not null then
            raise_application_error(-20045, 'Only the creator may resubmit a document returned to the creator.');
        end if;

        -- Preserve older route versions as CANCELLED for immutable audit,
        -- then rebuild a fresh route snapshot for the new version using the
        -- updated amount, item, and active configuration.
        l_workflow_id := pkg_df_rule.find_workflow(p_document_id);
        update df_document
           set version_no = l_new_version,
               workflow_id = l_workflow_id
         where document_id = p_document_id;
        pkg_df_document.create_version(p_document_id,
            coalesce(sys_context('APEX$SESSION','APP_USER'), to_char(p_emp_id)),
            p_comments);

        update df_document_route
           set status = 'CANCELLED'
         where document_id = p_document_id
           and route_version_no < l_new_version
           and status in ('WAITING','ACTIVE','RETURNED');

        pkg_df_rule.build_route(p_document_id, l_workflow_id);

        select route_id, assigned_emp_id into l_first_route, l_first_emp
          from (select route_id, assigned_emp_id from df_document_route
                 where document_id = p_document_id
                   and route_version_no = l_new_version
                 order by step_no) where rownum = 1;
        activate_route(p_document_id, l_first_route, p_emp_id);
        pkg_df_history.log_action(p_document_id, 'RESUBMITTED', p_emp_id, l_first_emp,
            p_route_id => l_first_route, p_from_status => 'RETURNED',
            p_to_status => 'IN_PROCESS', p_comments => p_comments);
    exception when no_data_found then
        raise_application_error(-20046, 'Document or route not found for resubmission.');
    end resubmit_document;

    procedure reject_document(
        p_document_id in number,
        p_emp_id      in number,
        p_comments    in varchar2) is
        l_task_id number;
        l_route_id number;
        l_can_reject varchar2(1);
        l_old_status varchar2(20);
    begin
        if trim(p_comments) is null then
            raise_application_error(-20047, 'Rejection reason is required.');
        end if;
        select t.task_id, t.route_id, r.can_reject_yn, d.current_status
          into l_task_id, l_route_id, l_can_reject, l_old_status
          from df_task t
          join df_document_route r on r.route_id = t.route_id
          join df_document d on d.document_id = t.document_id
         where t.document_id = p_document_id and t.task_type = 'WORKFLOW'
           and t.status = 'PENDING'
           and t.assigned_to_emp_id = p_emp_id
         for update of t.status;
        if l_can_reject <> 'Y' then
            raise_application_error(-20048, 'Reject is not allowed at this route step.');
        end if;
        update df_task set status = 'COMPLETED', completed_at = systimestamp,
               completion_comments = p_comments where task_id = l_task_id;
        update df_task set status = 'CANCELLED', completed_at = systimestamp
         where document_id = p_document_id and status in ('PENDING','WAITING_REVIEW');
        update df_document_route set status = 'CANCELLED'
         where document_id = p_document_id and status in ('WAITING','ACTIVE','RETURNED');
        update df_document set current_status = 'REJECTED', current_route_id = null,
               current_assignee_emp_id = null, closed_at = systimestamp
         where document_id = p_document_id;
        pkg_df_history.log_action(p_document_id, 'REJECTED', p_emp_id,
            p_route_id => l_route_id, p_task_id => l_task_id,
            p_from_status => l_old_status, p_to_status => 'REJECTED',
            p_comments => p_comments);
    exception when no_data_found then
        raise_application_error(-20049, 'No pending task belongs to this employee.');
    end reject_document;

    procedure cancel_document(
        p_document_id in number,
        p_emp_id      in number,
        p_comments    in varchar2) is
        l_creator number;
        l_status varchar2(20);
    begin
        if trim(p_comments) is null then
            raise_application_error(-20050, 'Cancellation reason is required.');
        end if;
        select creator_emp_id, current_status into l_creator, l_status
          from df_document where document_id = p_document_id for update;
        if l_creator <> p_emp_id or l_status not in ('DRAFT','RETURNED') then
            raise_application_error(-20051, 'Only the creator may cancel a DRAFT or RETURNED document.');
        end if;
        update df_task set status = 'CANCELLED', completed_at = systimestamp
         where document_id = p_document_id and status in ('PENDING','WAITING_REVIEW');
        update df_document_route set status = 'CANCELLED'
         where document_id = p_document_id and status in ('WAITING','ACTIVE','RETURNED');
        update df_document set current_status = 'CANCELLED', current_route_id = null,
               current_assignee_emp_id = null, closed_at = systimestamp
         where document_id = p_document_id;
        pkg_df_history.log_action(p_document_id, 'CANCELLED', p_emp_id,
            p_from_status => l_status, p_to_status => 'CANCELLED', p_comments => p_comments);
    exception when no_data_found then
        raise_application_error(-20052, 'Document not found: ' || p_document_id);
    end cancel_document;
end pkg_df_workflow;
/

-- =============================================================================
-- BEGIN: 06_review_distribution_packages.sql
-- =============================================================================
create or replace package pkg_df_review authid definer as
    procedure request_review(
        p_document_id in number,
        p_emp_id      in number,
        p_reviewer_emp_id in number,
        p_instruction in varchar2,
        p_due_at      in timestamp with local time zone default null);

    procedure complete_review(
        p_document_id in number,
        p_emp_id      in number,
        p_comments    in varchar2);
end pkg_df_review;
/

create or replace package body pkg_df_review as
    procedure request_review(
        p_document_id in number,
        p_emp_id      in number,
        p_reviewer_emp_id in number,
        p_instruction in varchar2,
        p_due_at      in timestamp with local time zone default null) is
        l_parent_task_id number;
        l_route_id number;
        l_can_review varchar2(1);
        l_allow_review varchar2(1);
        l_old_status varchar2(20);
        l_review_task_id number;
    begin
        if p_reviewer_emp_id is null or trim(p_instruction) is null then
            raise_application_error(-20060, 'Reviewer and review instruction are required.');
        end if;
        if pkg_df_actor.is_active_employee(p_reviewer_emp_id) <> 'Y' then
            raise_application_error(-20066, 'Reviewer employee is missing or inactive.');
        end if;
        if p_reviewer_emp_id = p_emp_id then
            raise_application_error(-20061, 'A task owner cannot send a review to themselves.');
        end if;

        select t.task_id, t.route_id, r.can_review_yn, dt.allow_review_yn, d.current_status
          into l_parent_task_id, l_route_id, l_can_review, l_allow_review, l_old_status
          from df_task t
          join df_document_route r on r.route_id = t.route_id
          join df_document d on d.document_id = t.document_id
          join df_document_type dt on dt.type_id = d.type_id
         where t.document_id = p_document_id
           and t.task_type = 'WORKFLOW'
           and t.status = 'PENDING'
           and t.assigned_to_emp_id = p_emp_id
         for update of t.status;
        if l_can_review <> 'Y' or l_allow_review <> 'Y' then
            raise_application_error(-20062, 'Review is not allowed for this document or route step.');
        end if;

        update df_task set status = 'WAITING_REVIEW' where task_id = l_parent_task_id;
        insert into df_task(
            document_id, route_id, task_type, assigned_to_emp_id,
            assigned_by_emp_id, due_at, parent_task_id, return_to_task_id, instruction)
        values (
            p_document_id, l_route_id, 'REVIEW', p_reviewer_emp_id,
            p_emp_id, p_due_at, l_parent_task_id, l_parent_task_id, p_instruction)
        returning task_id into l_review_task_id;

        update df_document set current_status = 'UNDER_REVIEW',
               current_assignee_emp_id = p_reviewer_emp_id
         where document_id = p_document_id;
        pkg_df_history.log_action(p_document_id, 'REVIEW_REQUESTED', p_emp_id,
            p_reviewer_emp_id, l_route_id, l_review_task_id,
            l_old_status, 'UNDER_REVIEW', p_instruction);
    exception when no_data_found then
        raise_application_error(-20063, 'No pending workflow task belongs to this employee.');
    end request_review;

    procedure complete_review(
        p_document_id in number,
        p_emp_id      in number,
        p_comments    in varchar2) is
        l_review_task_id number;
        l_parent_task_id number;
        l_route_id number;
        l_parent_emp number;
    begin
        if trim(p_comments) is null then
            raise_application_error(-20064, 'Review comments are required.');
        end if;
        select task_id, parent_task_id, route_id
          into l_review_task_id, l_parent_task_id, l_route_id
          from df_task
         where document_id = p_document_id and task_type = 'REVIEW'
           and status = 'PENDING'
           and assigned_to_emp_id = p_emp_id
         for update;

        select assigned_to_emp_id into l_parent_emp
          from df_task
         where task_id = l_parent_task_id and task_type = 'WORKFLOW'
           and status = 'WAITING_REVIEW'
         for update;

        update df_task set status = 'COMPLETED', completed_at = systimestamp,
               completion_comments = p_comments
         where task_id = l_review_task_id;
        update df_task set status = 'PENDING' where task_id = l_parent_task_id;
        update df_document set current_status = 'IN_PROCESS',
               current_assignee_emp_id = l_parent_emp
         where document_id = p_document_id;

        pkg_df_history.log_action(p_document_id, 'REVIEWED', p_emp_id,
            l_parent_emp, l_route_id, l_review_task_id,
            'UNDER_REVIEW', 'IN_PROCESS', p_comments);
    exception when no_data_found then
        raise_application_error(-20065, 'No pending review belongs to this employee, or its parent is no longer waiting.');
    end complete_review;
end pkg_df_review;
/

create or replace package pkg_df_distribution authid definer as
    procedure send_document(
        p_document_id      in number,
        p_sent_by_emp_id   in number,
        p_recipient_type   in varchar2,
        p_recipient_emp_id in number default null,
        p_recipient_dept_id in number default null,
        p_recipient_dept_code in varchar2 default null,
        p_message          in varchar2 default null);

    procedure mark_viewed(
        p_distribution_id in number,
        p_emp_id          in number);

    procedure acknowledge_document(
        p_distribution_id in number,
        p_emp_id          in number);
end pkg_df_distribution;
/

create or replace package body pkg_df_distribution as
    procedure send_document(
        p_document_id      in number,
        p_sent_by_emp_id   in number,
        p_recipient_type   in varchar2,
        p_recipient_emp_id in number default null,
        p_recipient_dept_id in number default null,
        p_recipient_dept_code in varchar2 default null,
        p_message          in varchar2 default null) is
        l_status varchar2(20);
        l_allowed varchar2(1);
        l_distribution_id number;
        l_type varchar2(20) := upper(trim(p_recipient_type));
        l_to varchar2(200);
        l_count number;
    begin
        select d.current_status, dt.allow_distribution_yn
          into l_status, l_allowed
          from df_document d join df_document_type dt on dt.type_id = d.type_id
         where d.document_id = p_document_id;
        if l_status not in ('APPROVED','CLOSED') or l_allowed <> 'Y' then
            raise_application_error(-20070, 'Only approved documents enabled for distribution may be sent.');
        end if;
        if l_type = 'EMPLOYEE' and p_recipient_emp_id is not null
           and p_recipient_dept_id is null and p_recipient_dept_code is null then
            if pkg_df_actor.is_active_employee(p_recipient_emp_id) <> 'Y' then
                raise_application_error(-20075, 'Recipient employee is missing or inactive.');
            end if;
            begin
                select coalesce(upper(e.emp_id), to_char(e.id))
                  into l_to
                  from employees e
                 where e.id = p_recipient_emp_id;
            exception when no_data_found then
                l_to := to_char(p_recipient_emp_id);
            end;
        elsif l_type = 'DEPARTMENT' and p_recipient_dept_id is not null
           and p_recipient_emp_id is null then
            select count(*) into l_count from employees e
             where e.dept_id = p_recipient_dept_id and nvl(e.status,0) = 1;
            if l_count = 0 then
                raise_application_error(-20076, 'Recipient department has no active employee.');
            end if;
            l_to := nvl(p_recipient_dept_code, to_char(p_recipient_dept_id));
        else
            raise_application_error(-20071,
                'Recipient must be one internal EMPLOYEE or DEPARTMENT. External recipients are disabled.');
        end if;

        insert into df_distribution(
            document_id, recipient_type, recipient_emp_id,
            recipient_dept_id, recipient_dept_code,
            sent_by_emp_id, message)
        values (p_document_id, l_type, p_recipient_emp_id,
            p_recipient_dept_id, p_recipient_dept_code,
            p_sent_by_emp_id, p_message)
        returning distribution_id into l_distribution_id;
        pkg_df_history.log_action(p_document_id, 'DISTRIBUTED', p_sent_by_emp_id,
            case when l_type = 'EMPLOYEE' then p_recipient_emp_id end,
            p_comments => 'To ' || l_type || ': ' || l_to ||
                case when p_message is not null then ' - ' || p_message end);
    exception when no_data_found then
        raise_application_error(-20072, 'Document not found: ' || p_document_id);
    end send_document;

    procedure mark_viewed(
        p_distribution_id in number,
        p_emp_id          in number) is
        l_document_id number;
    begin
        update df_distribution
           set delivery_status = case when delivery_status = 'UNREAD' then 'READ' else delivery_status end,
               viewed_at = nvl(viewed_at, systimestamp)
         where distribution_id = p_distribution_id
           and recipient_type = 'EMPLOYEE'
           and recipient_emp_id = p_emp_id
        returning document_id into l_document_id;
        pkg_df_history.log_action(l_document_id, 'VIEWED', p_emp_id,
            p_from_status => 'UNREAD', p_to_status => 'READ');
    exception when no_data_found then
        raise_application_error(-20073, 'Employee distribution was not found for this user.');
    end mark_viewed;

    procedure acknowledge_document(
        p_distribution_id in number,
        p_emp_id          in number) is
        l_document_id number;
        l_old_status varchar2(20);
    begin
        select document_id, delivery_status into l_document_id, l_old_status
          from df_distribution
         where distribution_id = p_distribution_id
           and recipient_type = 'EMPLOYEE'
           and recipient_emp_id = p_emp_id
         for update;
        update df_distribution set delivery_status = 'ACKNOWLEDGED',
               viewed_at = nvl(viewed_at, systimestamp), acknowledged_at = systimestamp
         where distribution_id = p_distribution_id;
        pkg_df_history.log_action(l_document_id, 'ACKNOWLEDGED', p_emp_id,
            p_from_status => l_old_status, p_to_status => 'ACKNOWLEDGED');
    exception when no_data_found then
        raise_application_error(-20074, 'Employee distribution was not found for this user.');
    end acknowledge_document;
end pkg_df_distribution;
/

-- =============================================================================
-- BEGIN: 07_apex_views.sql
-- =============================================================================
-- =============================================================================
-- HR / Organization Reference Views, Security Package, and APEX Reporting Views
-- Master tables referenced:
--   EMPLOYEES, COMPANY, DEPARTMENTS, DESIGNATIONS, BRANCH_DEPO
--   (Both EMPLOYEES.BRANCH_ID [unit] and EMPLOYEES.LOC_ID [location] -> BRANCH_DEPO.ID)
-- =============================================================================

create or replace view v_df_company as
select c.id company_id,
       trim(c.code) company_code,
       trim(c.name) company_name,
       case
           when trim(c.code) is not null and trim(c.name) is not null
           then trim(c.code) || ' - ' || trim(c.name)
           else coalesce(trim(c.name), trim(c.code), 'Company ' || c.id)
       end display_label
  from company c;

create or replace view v_df_department as
select d.id department_id,
       trim(d.dept_name) department_name,
       d.com_id company_id,
       trim(c.code) company_code,
       trim(c.name) company_name,
       case
           when trim(c.code) is not null and trim(d.dept_name) is not null
           then trim(d.dept_name) || ' (' || trim(c.code) || ')'
           else coalesce(trim(d.dept_name), 'Department ' || d.id)
       end display_label
  from departments d
  left join company c on c.id = d.com_id;

create or replace view v_df_designation as
select g.id designation_id,
       trim(g.code) designation_code,
       trim(g.designation) designation_name,
       g.cata,
       g.grade,
       g.sl
  from designations g;

create or replace view v_df_branch_depo as
select b.id branch_depo_id,
       trim(b.code) branch_code,
       trim(b.name) branch_name,
       nvl(b.is_depo, 0) is_depo,
       case when nvl(b.is_depo, 0) = 1 then 'Depo' else 'Branch' end branch_type,
       case
           when trim(b.code) is not null and trim(b.name) is not null
           then trim(b.code) || ' - ' || trim(b.name)
           else coalesce(trim(b.name), trim(b.code), 'Branch ' || b.id)
       end display_label
  from branch_depo b;

create or replace view v_df_employee as
select e.id employee_id,
       upper(e.emp_id) employee_code,
       trim(e.f_name || ' ' || e.l_name) employee_name,
       e.email,
       e.mobile,
       e.dept_id department_id,
       trim(dep.dept_name) department_name,
       e.branch_id unit_id,
       trim(br.code) unit_code,
       trim(br.name) unit_name,
       e.com_id company_id,
       trim(co.code) company_code,
       trim(co.name) company_name,
       e.loc_id location_id,
       trim(loc.code) location_code,
       trim(loc.name) location_name,
       e.desig_id designation_id,
       trim(des.code) designation_code,
       trim(des.designation) designation_name,
       e.job_id,
       e.user_grp,
       case when nvl(e.user_grp, 0) = 1 then 'Y' else 'N' end is_super_admin_yn,
       e.status,
       case when nvl(e.status,0) = 1 then 'Y' else 'N' end active_yn
  from employees e
  left join company co on co.id = e.com_id
  left join departments dep on dep.id = e.dept_id
  left join branch_depo br on br.id = e.branch_id
  left join branch_depo loc on loc.id = e.loc_id
  left join designations des on des.id = e.desig_id;

create or replace view v_df_role_assignment_admin as
select ra.assignment_id,
       ra.role_id,
       r.role_code,
       r.role_name,
       ra.emp_id,
       upper(e.emp_id) emp_code,
       trim(e.f_name || ' ' || e.l_name) employee_name,
       trim(des.designation) designation_name,
       e.email,
       case when nvl(e.status, 0) = 1 then 'Y' else 'N' end emp_active_yn,
       ra.company_id,
       coalesce(ra.company_code, trim(co.code)) company_code,
       trim(co.name) company_name,
       ra.unit_id,
       coalesce(ra.unit_code, trim(br.code)) unit_code,
       trim(br.name) unit_name,
       ra.location_id,
       coalesce(ra.location_code, trim(loc.code)) location_code,
       trim(loc.name) location_name,
       ra.department_id,
       coalesce(ra.department_code, trim(dep.dept_name)) department_code,
       trim(dep.dept_name) department_name,
       (case when ra.company_id is not null then 1 else 0 end +
        case when ra.unit_id is not null then 1 else 0 end +
        case when ra.location_id is not null then 1 else 0 end +
        case when ra.department_id is not null then 1 else 0 end) scope_specificity,
       case
           when ra.company_id is null
            and ra.unit_id is null
            and ra.location_id is null
            and ra.department_id is null
           then 'Global (All Scopes)'
           else ltrim(
               case when ra.company_id is not null
                    then ' / Co:' || coalesce(trim(co.code), ra.company_code, trim(co.name), to_char(ra.company_id)) end ||
               case when ra.unit_id is not null
                    then ' / Br:' || coalesce(trim(br.name), trim(br.code), ra.unit_code, to_char(ra.unit_id)) end ||
               case when ra.location_id is not null
                    then ' / Loc:' || coalesce(trim(loc.name), trim(loc.code), ra.location_code, to_char(ra.location_id)) end ||
               case when ra.department_id is not null
                    then ' / Dept:' || coalesce(trim(dep.dept_name), ra.department_code, to_char(ra.department_id)) end,
               ' /')
       end scope_summary,
       ra.priority_no,
       ra.effective_from,
       ra.effective_to,
       ra.active_yn,
       case
           when ra.active_yn = 'N' then 'INACTIVE'
           when trunc(sysdate) < ra.effective_from then 'FUTURE'
           when ra.effective_to is not null and trunc(sysdate) > ra.effective_to then 'EXPIRED'
           else 'CURRENT'
       end effective_status,
       (select count(*)
          from df_document_route dr
          join df_document d on d.document_id = dr.document_id
          left join employees ce on ce.id = d.creator_emp_id
         where dr.assigned_role_id = ra.role_id
           and (dr.assigned_emp_id = ra.emp_id or dr.delegated_from_emp_id = ra.emp_id)
           and (ra.company_id is null or ra.company_id = nvl(d.company_id, ce.com_id))
           and (ra.unit_id is null or ra.unit_id = nvl(d.unit_id, ce.branch_id))
           and (ra.location_id is null or ra.location_id = nvl(d.location_id, ce.loc_id))
           and (ra.department_id is null or ra.department_id = d.department_id or ra.department_id = ce.dept_id)) tx_usage_count,
       case
           when exists (
               select 1
                 from df_document_route dr
                 join df_document d on d.document_id = dr.document_id
                 left join employees ce on ce.id = d.creator_emp_id
                where dr.assigned_role_id = ra.role_id
                  and (dr.assigned_emp_id = ra.emp_id or dr.delegated_from_emp_id = ra.emp_id)
                  and (ra.company_id is null or ra.company_id = nvl(d.company_id, ce.com_id))
                  and (ra.unit_id is null or ra.unit_id = nvl(d.unit_id, ce.branch_id))
                  and (ra.location_id is null or ra.location_id = nvl(d.location_id, ce.loc_id))
                  and (ra.department_id is null or ra.department_id = d.department_id or ra.department_id = ce.dept_id)
           ) then 'N'
           else 'Y'
       end can_delete_yn,
       ra.created_by,
       ra.created_at
  from df_role_assignment ra
  join df_role r on r.role_id = ra.role_id
  left join employees e on e.id = ra.emp_id
  left join designations des on des.id = e.desig_id
  left join company co on co.id = ra.company_id
  left join branch_depo br on br.id = ra.unit_id
  left join branch_depo loc on loc.id = ra.location_id
  left join departments dep on dep.id = ra.department_id;

-- PKG_DF_SECURITY is defined in 03_core_packages.sql so core document/workflow
-- packages and all APEX views/APIs share one canonical security package.

create or replace view v_df_my_inbox as
select t.task_id, t.document_id, t.route_id, d.document_no, d.subject,
       dt.type_name, r.step_name, r.action_required, d.priority_code,
       d.current_status, t.assigned_at, t.due_at,
       d.creator_emp_id, ce.employee_code creator_emp_code,
       ce.employee_name creator_name,
       ce.designation_name creator_designation,
       coalesce(trim(dep.dept_name), d.department_code) department_name,
       coalesce(trim(loc.name), d.location_code) location_name,
       round((cast(systimestamp as date) - cast(t.assigned_at as date)) * 24, 2) elapsed_hours
  from df_task t
  join df_document d on d.document_id = t.document_id
  join df_document_type dt on dt.type_id = d.type_id
  join df_document_route r on r.route_id = t.route_id
  left join v_df_employee ce on ce.employee_id = d.creator_emp_id
  left join departments dep on dep.id = d.department_id
  left join branch_depo loc on loc.id = d.location_id
 where t.task_type = 'WORKFLOW' and t.status = 'PENDING'
   and t.assigned_to_emp_id = pkg_df_security.current_emp_id;

create or replace view v_df_review_inbox as
select t.task_id, t.document_id, t.parent_task_id, d.document_no, d.subject,
       dt.type_name, t.assigned_by_emp_id requested_by_emp_id,
       re.employee_code requested_by_emp_code,
       re.employee_name requested_by_name,
       re.designation_name requested_by_designation,
       t.instruction, t.assigned_at, t.due_at
  from df_task t
  join df_document d on d.document_id = t.document_id
  join df_document_type dt on dt.type_id = d.type_id
  left join v_df_employee re on re.employee_id = t.assigned_by_emp_id
 where t.task_type = 'REVIEW' and t.status = 'PENDING'
   and t.assigned_to_emp_id = pkg_df_security.current_emp_id;

create or replace view v_df_my_submitted as
select d.document_id, d.document_no, d.subject, dt.type_name,
       d.current_status, d.current_assignee_emp_id,
       ae.employee_code current_assignee_emp_code,
       ae.employee_name current_assignee_name,
       d.total_amount, d.currency_code, d.document_date, d.submitted_at, d.approved_at
  from df_document d
  join df_document_type dt on dt.type_id = d.type_id
  left join v_df_employee ae on ae.employee_id = d.current_assignee_emp_id
 where d.creator_emp_id = pkg_df_security.current_emp_id;

create or replace view v_df_document_tracking as
select d.document_id, d.document_no, d.subject, dt.type_name,
       d.current_status, d.current_assignee_emp_id,
       ae.employee_code current_assignee_emp_code,
       ae.employee_name current_assignee_name,
       ae.designation_name current_assignee_designation,
       r.step_name current_step_name,
       t.assigned_at pending_since,
       round((cast(systimestamp as date) - cast(t.assigned_at as date)) * 24, 2) elapsed_hours,
       d.creator_emp_id,
       ce.employee_code creator_emp_code,
       ce.employee_name creator_name,
       d.department_id, coalesce(d.department_code, trim(dep.dept_name)) department_code,
       trim(dep.dept_name) department_name,
       d.company_id, coalesce(d.company_code, trim(co.code)) company_code,
       trim(co.name) company_name,
       d.unit_id, coalesce(d.unit_code, trim(br.code)) unit_code,
       trim(br.name) unit_name,
       d.location_id, coalesce(d.location_code, trim(loc.code)) location_code,
       trim(loc.name) location_name,
       d.total_amount, d.currency_code
  from df_document d
  join df_document_type dt on dt.type_id = d.type_id
  left join df_document_route r on r.route_id = d.current_route_id
  left join df_task t on t.route_id = d.current_route_id
       and t.task_type = 'WORKFLOW' and t.status in ('PENDING','WAITING_REVIEW')
  left join v_df_employee ce on ce.employee_id = d.creator_emp_id
  left join v_df_employee ae on ae.employee_id = d.current_assignee_emp_id
  left join company co on co.id = d.company_id
  left join departments dep on dep.id = d.department_id
  left join branch_depo br on br.id = d.unit_id
  left join branch_depo loc on loc.id = d.location_id;

create or replace view v_df_document_timeline as
select h.action_id, h.document_id, h.action_at, h.action_type,
       h.action_by_emp_id, by_emp.employee_code action_by_emp_code,
       by_emp.employee_name action_by_name,
       by_emp.designation_name action_by_designation,
       h.action_to_emp_id, to_emp.employee_code action_to_emp_code,
       to_emp.employee_name action_to_name,
       to_emp.designation_name action_to_designation,
       h.comments,
       h.from_status, h.to_status, r.step_no, r.step_name
  from df_action_history h
  left join df_document_route r on r.route_id = h.route_id
  left join v_df_employee by_emp on by_emp.employee_id = h.action_by_emp_id
  left join v_df_employee to_emp on to_emp.employee_id = h.action_to_emp_id;

create or replace view v_df_route_status as
select r.route_id, r.document_id, r.route_version_no, r.step_no, r.step_name, r.step_type,
       r.action_required, r.assigned_emp_id, e.employee_code assigned_emp_code,
       e.employee_name assigned_employee_name,
       e.designation_name assigned_designation,
       ro.role_code, ro.role_name,
       r.delegated_from_emp_id, de.employee_code delegated_from_emp_code,
       de.employee_name delegated_from_name,
       r.status, r.is_final_yn,
       r.started_at, r.completed_at
  from df_document_route r
  join df_document d on d.document_id = r.document_id
                     and r.route_version_no = d.version_no
  left join df_role ro on ro.role_id = r.assigned_role_id
  left join v_df_employee e on e.employee_id = r.assigned_emp_id
  left join v_df_employee de on de.employee_id = r.delegated_from_emp_id;

create or replace view v_df_route_history as
select r.route_id, r.document_id, r.route_version_no, r.step_no, r.step_name, r.step_type,
       r.action_required, r.assigned_emp_id, e.employee_code assigned_emp_code,
       e.employee_name assigned_employee_name,
       e.designation_name assigned_designation,
       ro.role_code, ro.role_name,
       r.delegated_from_emp_id, de.employee_code delegated_from_emp_code,
       de.employee_name delegated_from_name,
       r.status, r.is_final_yn,
       case when r.route_version_no = d.version_no then 'Y' else 'N' end is_current_version_yn,
       r.started_at, r.completed_at
  from df_document_route r
  join df_document d on d.document_id = r.document_id
  left join df_role ro on ro.role_id = r.assigned_role_id
  left join v_df_employee e on e.employee_id = r.assigned_emp_id
  left join v_df_employee de on de.employee_id = r.delegated_from_emp_id;

create or replace view v_df_received_documents as
select x.distribution_id, x.document_id, d.document_no, d.subject,
       dt.type_name, x.recipient_type, x.recipient_dept_id,
       coalesce(x.recipient_dept_code, trim(dep.dept_name)) recipient_dept_code,
       trim(dep.dept_name) recipient_dept_name,
       x.sent_by_emp_id, se.employee_code sent_by_emp_code,
       se.employee_name sent_by_name,
       x.sent_at, x.delivery_status,
       x.viewed_at, x.acknowledged_at, x.message
  from df_distribution x
  join df_document d on d.document_id = x.document_id
  join df_document_type dt on dt.type_id = d.type_id
  left join departments dep on dep.id = x.recipient_dept_id
  left join v_df_employee se on se.employee_id = x.sent_by_emp_id
 where (x.recipient_type = 'EMPLOYEE'
        and x.recipient_emp_id = pkg_df_security.current_emp_id)
    or (x.recipient_type = 'DEPARTMENT'
        and x.recipient_dept_id = (
            select e.department_id
              from v_df_employee e
             where e.employee_id = pkg_df_security.current_emp_id));

create or replace view v_df_dashboard_counts as
select
    (select count(*) from df_task where task_type = 'WORKFLOW' and status = 'PENDING'
      and assigned_to_emp_id = pkg_df_security.current_emp_id) my_pending,
    (select count(*) from df_task where task_type = 'REVIEW' and status = 'PENDING'
      and assigned_to_emp_id = pkg_df_security.current_emp_id) review_requests,
    (select count(*) from df_document where current_status = 'RETURNED'
      and current_assignee_emp_id = pkg_df_security.current_emp_id) returned_documents,
    (select count(*) from df_document where current_status = 'DRAFT'
      and creator_emp_id = pkg_df_security.current_emp_id) my_drafts,
    (select count(*) from df_document where current_status = 'APPROVED'
      and approved_at >= trunc(systimestamp)) approved_today
from dual;

-- =============================================================================
-- BEGIN: 08_seed_configuration.sql
-- =============================================================================
-- =============================================================================
-- Clean, Non-Destructive Baseline Seed Configuration
-- Safe on both fresh and already-configured schemas (zero hardcoded PKs,
-- zero hardcoded legacy employee codes; all role assignments and item experts
-- are managed directly through APEX Pages 102, 103, 105/107).
-- =============================================================================

-- 1. Core and optional higher-tier roles (inserts missing role codes only)
merge into df_role d using (
    select 'DEPT_HEAD' role_code, 'Department Head' role_name from dual union all
    select 'PURCHASE_HEAD', 'Head of Purchase Department (Local)' from dual union all
    select 'ACCOUNTS_HEAD', 'Accounts Head' from dual union all
    select 'CFO', 'Finance Director / CFO' from dual union all
    select 'CONCERNED_ED', 'Concerned Executive Director' from dual union all
    select 'MANAGING_DIRECTOR', 'Managing Director' from dual union all
    select 'PURCHASE_HEAD_IMPORT', 'Head of Purchase Department (Import)' from dual union all
    select 'DEALING_OFFICER', 'Dealing Officer (Purchase)' from dual union all
    select 'EXECUTIVE_COMMITTEE', 'Executive Committee (EC)' from dual union all
    select 'BOARD_OF_DIRECTORS', 'Board of Directors' from dual
) s on (upper(d.role_code) = upper(s.role_code))
when not matched then insert(role_code, role_name)
values(s.role_code, s.role_name);

-- 2. Standard 7 document types (inserts missing type codes only)
merge into df_document_type d using (
    select 'GEN' type_code, 'General Note / Memo' type_name, 'GENE' prefix, 'N' purchase from dual union all
    select 'OO',  'Office Order / Memo', 'OO', 'N' from dual union all
    select 'CIR', 'Notice / Circular', 'CIR', 'N' from dual union all
    select 'DEP', 'Departmental Note', 'DEP', 'N' from dual union all
    select 'MAN', 'Manpower Note', 'MAN', 'N' from dual union all
    select 'MOM', 'Meeting Minutes', 'MOM', 'N' from dual union all
    select 'PUR', 'Procurement Note', 'PUR', 'Y' from dual
) s on (upper(d.type_code) = upper(s.type_code))
when not matched then insert(type_code, type_name, number_prefix, is_purchase_yn)
values(s.type_code, s.type_name, s.prefix, s.purchase);

-- 3. Global default number format templates for every active document type.
--    At submission, each (Type, Company, Location) auto-provisions its own
--    independent serial counter with {COMP}-{LOC} tokens.
merge into df_number_format d using (
    select type_id, number_prefix prefix
      from df_document_type
     where active_yn = 'Y'
) s on (d.type_id = s.type_id and d.company_id is null and d.location_id is null)
when not matched then insert(type_id, prefix, reset_type, format_mask, sequence_width)
values(s.type_id, s.prefix, 'MONTHLY', '{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}', 5);

-- 4. Baseline workflows and Unified Pre-Procurement Approx. Amount ladder
--    (non-destructive: only adds missing baseline workflows/rules; never
--    overwrites custom workflows or custom 5+ tier policies configured in APEX)
declare
    l_wf_id      number;
    l_pur_wf_id  number;
    l_rule_id    number;
    l_cnt        number;
begin
    for dt in (
        select type_id, type_code, type_name, is_purchase_yn
          from df_document_type
         where active_yn = 'Y'
         order by type_id
    ) loop
        select count(*) into l_cnt
          from df_workflow
         where type_id = dt.type_id
            or (upper(workflow_code) = upper(dt.type_code) || '_STANDARD' and version_no = 1);

        if l_cnt = 0 then
            insert into df_workflow(
                workflow_code, workflow_name, type_id, version_no, priority_no, active_yn)
            values (
                upper(dt.type_code) || '_STANDARD',
                dt.type_name || ' Standard Workflow',
                dt.type_id, 1, 100, 'Y')
            returning workflow_id into l_wf_id;

            if dt.is_purchase_yn = 'N' then
                insert into df_workflow_step(workflow_id, step_no, step_name, step_type, actor_type, action_required)
                values (l_wf_id, 10, 'Department Review', 'RECOMMEND', 'DEPT_HEAD', 'RECOMMEND');
                insert into df_workflow_step(workflow_id, step_no, step_name, step_type, actor_type, action_required)
                values (l_wf_id, 20, 'Executive Review', 'RECOMMEND', 'CONCERNED_ED', 'RECOMMEND');
                insert into df_workflow_step(workflow_id, step_no, step_name, step_type, actor_type, actor_id, action_required)
                values (l_wf_id, 30, 'Final Approval', 'FINAL_APPROVAL', 'ROLE', 'MANAGING_DIRECTOR', 'APPROVE');
            else
                insert into df_workflow_step(workflow_id, step_no, step_name, step_type, actor_type, action_required)
                values (l_wf_id, 10, 'Department Review', 'RECOMMEND', 'DEPT_HEAD', 'RECOMMEND');
                insert into df_workflow_step(workflow_id, step_no, step_name, step_type, actor_type, action_required)
                values (l_wf_id, 20, 'Item Expert Review', 'REVIEW', 'ITEM_EXPERT', 'RECOMMEND');
            end if;
        end if;
    end loop;

    -- Locate primary Procurement workflow dynamically
    begin
        select workflow_id into l_pur_wf_id
          from (
                select w.workflow_id
                  from df_workflow w
                  join df_document_type dt on dt.type_id = w.type_id
                 where dt.is_purchase_yn = 'Y'
                   and w.active_yn = 'Y'
                 order by case when w.company_id is null and w.location_id is null then 0 else 1 end,
                          w.workflow_id
               )
         where rownum = 1;
    exception
        when no_data_found then
            l_pur_wf_id := null;
    end;

    if l_pur_wf_id is not null then
        -- Ensure Dept Head (10) and Item Expert (20) fixed steps exist
        merge into df_workflow_step d using (select l_pur_wf_id workflow_id from dual) s
          on (d.workflow_id = s.workflow_id and d.step_no = 10)
        when not matched then insert(workflow_id, step_no, step_name, step_type, actor_type, action_required)
        values(s.workflow_id, 10, 'Department Review', 'RECOMMEND', 'DEPT_HEAD', 'RECOMMEND');

        merge into df_workflow_step d using (select l_pur_wf_id workflow_id from dual) s
          on (d.workflow_id = s.workflow_id and d.step_no = 20)
        when not matched then insert(workflow_id, step_no, step_name, step_type, actor_type, action_required)
        values(s.workflow_id, 20, 'Item Expert Review', 'REVIEW', 'ITEM_EXPERT', 'RECOMMEND');

        -- Deactivate old fixed step 30 (Purchase Review) if present from an earlier seed
        update df_workflow_step
           set active_yn = 'N'
         where workflow_id = l_pur_wf_id
           and step_no = 30
           and actor_type = 'ROLE'
           and actor_id = 'PURCHASE_HEAD';

        -- Only create default Pre-Procurement approval rule if none exists yet on this workflow
        select count(*) into l_cnt
          from df_approval_rule
         where workflow_id = l_pur_wf_id
           and active_yn = 'Y';

        if l_cnt = 0 then
            insert into df_approval_rule(
                workflow_id, rule_name, approval_mode, min_amount, max_amount, priority_no)
            values (
                l_pur_wf_id,
                'Pre-Procurement Financial Delegation (Unified Approx. Amount)',
                'CUMULATIVE', 0, null, 100)
            returning rule_id into l_rule_id;

            insert into df_approval_rule_step(rule_id, step_no, step_name, actor_type, actor_id, action_required, approval_limit)
            values (l_rule_id, 40, 'Head of Purchase Dept. (HPD)', 'ROLE', 'PURCHASE_HEAD', 'APPROVE', 10000);
            insert into df_approval_rule_step(rule_id, step_no, step_name, actor_type, actor_id, action_required, approval_limit)
            values (l_rule_id, 50, 'Concerned ED', 'CONCERNED_ED', null, 'APPROVE', 50000);
            insert into df_approval_rule_step(rule_id, step_no, step_name, actor_type, actor_id, action_required, approval_limit)
            values (l_rule_id, 60, 'Finance Director (FD)', 'ROLE', 'CFO', 'APPROVE', 200000);
            insert into df_approval_rule_step(rule_id, step_no, step_name, actor_type, actor_id, action_required, approval_limit)
            values (l_rule_id, 70, 'Managing Director (MD)', 'ROLE', 'MANAGING_DIRECTOR', 'APPROVE', null);
        end if;
    end if;
end;
/

commit;

-- =============================================================================
-- BEGIN: 14_approval_rule_api.sql
-- =============================================================================
-- =============================================================================
-- Approval Policy Data and Business Logic API (Oracle 19c / APEX 21.2)
-- Objects created:
--   1. V_DF_APPROVAL_RULE_ADMIN  (admin view with specificity, status, counts)
--   2. PKG_DF_APPROVAL_RULE_API  (pure DB validation, JSON providers, atomic DML)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - UI markup lives in apex_pages_106_108_approval_policy/p106_approval_policy_list_html.sql
--     and apex_pages_106_108_approval_policy/p108_approval_policy_entry_html.sql.
--   - AJAX callbacks live in p106_approval_policy_list_ajax.sql / p108_approval_policy_entry_ajax.sql.
--   - CSS and JS live in approval_policy.css, p106_approval_policy_list.js, and p108_approval_policy_entry.js.
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace view v_df_approval_rule_admin as
select r.rule_id,
       r.workflow_id,
       w.workflow_code,
       w.workflow_name,
       w.version_no,
       w.type_id,
       dt.type_code,
       dt.type_name,
       r.rule_name,
       r.approval_mode,
       r.company_id,
       coalesce(r.company_code, trim(co.code)) company_code,
       r.unit_id,
       coalesce(r.unit_code, trim(br.code)) unit_code,
       r.location_id,
       coalesce(r.location_code, trim(loc.code)) location_code,
       r.item_category_id,
       r.item_category_code,
       r.item_id,
       i.item_code,
       i.item_name,
       r.min_amount,
       r.max_amount,
       r.priority_no,
       r.effective_from,
       r.effective_to,
       r.active_yn,
       (case when r.item_id is not null then 16 else 0 end +
        case when r.item_category_id is not null then 8 else 0 end +
        case when r.company_id is not null then 4 else 0 end +
        case when r.location_id is not null then 2 else 0 end +
        case when r.unit_id is not null then 1 else 0 end) scope_specificity,
       case
           when r.item_id is null
            and r.item_category_id is null
            and r.company_id is null
            and r.location_id is null
            and r.unit_id is null
           then 'Global (All Scopes)'
           else ltrim(
               case when r.company_id is not null
                    then ' / Co:' || coalesce(trim(co.code), r.company_code, trim(co.name), to_char(r.company_id)) end ||
               case when r.unit_id is not null
                    then ' / Br:' || coalesce(trim(br.name), trim(br.code), r.unit_code, to_char(r.unit_id)) end ||
               case when r.location_id is not null
                    then ' / Loc:' || coalesce(trim(loc.name), trim(loc.code), r.location_code, to_char(r.location_id)) end ||
               case when r.item_category_id is not null
                    then ' / Cat:' || nvl(r.item_category_code, to_char(r.item_category_id)) end ||
               case when r.item_id is not null
                    then ' / Item:' || nvl(i.item_name, to_char(r.item_id)) end,
               ' /')
       end scope_summary,
       case
           when r.active_yn = 'N' then 'INACTIVE'
           when trunc(sysdate) < r.effective_from then 'FUTURE'
           when r.effective_to is not null and trunc(sysdate) > r.effective_to then 'EXPIRED'
           else 'CURRENT'
       end effective_status,
       (select count(*)
          from df_approval_rule_step s
         where s.rule_id = r.rule_id
           and s.active_yn = 'Y') active_step_count,
       (select count(*)
          from df_approval_rule_step s
         where s.rule_id = r.rule_id) total_step_count,
       (select count(*)
          from df_document_route dr
          join df_approval_rule_step s on s.rule_step_id = dr.source_id
         where dr.source_type = 'APPROVAL_RULE'
           and s.rule_id = r.rule_id) tx_usage_count,
       case
           when exists (
               select 1
                 from df_document_route dr
                 join df_approval_rule_step s on s.rule_step_id = dr.source_id
                where dr.source_type = 'APPROVAL_RULE'
                  and s.rule_id = r.rule_id
           ) then 'N'
           else 'Y'
       end can_delete_yn,
       r.created_by,
       r.created_at
  from df_approval_rule r
  join df_workflow w on w.workflow_id = r.workflow_id
  join df_document_type dt on dt.type_id = w.type_id
  left join df_item i on i.item_id = r.item_id
  left join company co on co.id = r.company_id
  left join branch_depo br on br.id = r.unit_id
  left join branch_depo loc on loc.id = r.location_id;

create or replace package pkg_df_approval_rule_api authid definer as
    -- Display formatting helpers for UI regions
    function fmt_amount(p_amount in number) return varchar2;
    function fmt_actor_label(p_actor_type in varchar2, p_actor_id in varchar2) return varchar2;

    -- Server-side header and cumulative ladder validation
    procedure validate_policy_and_ladder(p_rule_id in number);

    -- Page 108 initial state JSON (rule, steps, LOVs, fixed workflow steps)
    function get_editor_bootstrap_json(p_rule_id in number default null) return clob;

    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN (for JSON script blocks)
    procedure emit_clob(p_clob in clob);

    -- Transactional business operations (called from APEX Ajax Callbacks)
    procedure toggle_rule_active(
        p_rule_id   in number,
        p_target_yn in varchar2
    );

    procedure clone_rule(
        p_source_rule_id in  number,
        p_new_rule_id    out number
    );

    procedure delete_rule(
        p_rule_id in number,
        p_emp_id  in number default null
    );

    procedure delete_rule_step(
        p_rule_step_id in number,
        p_emp_id       in number default null
    );

    procedure save_policy_json(
        p_payload in  clob,
        p_rule_id out number
    );

    -- JSON array writers for APEX Ajax Callbacks
    procedure write_steps_json(p_rule_id in number);
    procedure write_employee_search_json(p_query in varchar2);
    procedure write_workflow_context_json(p_workflow_id in number);
end pkg_df_approval_rule_api;
/

create or replace package body pkg_df_approval_rule_api as

    -- -------------------------------------------------------------------------
    -- Internal JSON parsing helpers (Oracle 19c JSON_OBJECT_T)
    -- -------------------------------------------------------------------------
    function json_str(p_obj in json_object_t, p_key in varchar2) return varchar2 is
        l_elem json_element_t;
    begin
        if not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_string then
            return trim(p_obj.get_string(p_key));
        end if;
        return trim(l_elem.to_string);
    end json_str;

    function json_num(
        p_obj        in json_object_t,
        p_key        in varchar2,
        p_field_name in varchar2
    ) return number is
        l_elem json_element_t;
        l_raw  varchar2(200);
    begin
        if not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_number then
            return p_obj.get_number(p_key);
        end if;
        l_raw := trim(replace(p_obj.get_string(p_key), ',', ''));
        if l_raw is null then
            return null;
        end if;
        return to_number(l_raw, '999999999999999999999999D9999999999', 'NLS_NUMERIC_CHARACTERS=''.,''');
    exception
        when value_error then
            begin
                return to_number(l_raw);
            exception
                when value_error then
                    raise_application_error(-20101, p_field_name || ' must be a valid number.');
            end;
    end json_num;

    function json_date(
        p_obj        in json_object_t,
        p_key        in varchar2,
        p_field_name in varchar2
    ) return date is
        l_raw varchar2(50);
    begin
        l_raw := json_str(p_obj, p_key);
        if l_raw is null then
            return null;
        end if;
        return to_date(substr(l_raw, 1, 10), 'YYYY-MM-DD');
    exception
        when others then
            raise_application_error(-20102, p_field_name || ' must be a valid date (YYYY-MM-DD).');
    end json_date;

    -- -------------------------------------------------------------------------
    -- Formatting helpers
    -- -------------------------------------------------------------------------
    function fmt_amount(p_amount in number) return varchar2 is
    begin
        if p_amount is null then
            return 'Unlimited';
        end if;
        if p_amount = trunc(p_amount) then
            return trim(to_char(p_amount, 'FM999G999G999G990'));
        else
            return trim(to_char(p_amount, 'FM999G999G999G990D00'));
        end if;
    end fmt_amount;

    function fmt_actor_label(p_actor_type in varchar2, p_actor_id in varchar2) return varchar2 is
        l_label varchar2(300);
        l_raw   varchar2(60) := trim(p_actor_id);
    begin
        case p_actor_type
            when 'EMPLOYEE' then
                begin
                    if regexp_like(l_raw, '^\d+$') then
                        select trim(e.f_name || ' ' || e.l_name) ||
                               case when e.emp_id is not null then ' (' || upper(e.emp_id) || ')' end
                          into l_label
                          from employees e
                         where e.id = to_number(l_raw);
                    else
                        select lbl into l_label
                          from (
                                select trim(e.f_name || ' ' || e.l_name) || ' (' || upper(e.emp_id) || ')' lbl
                                  from employees e
                                 where upper(e.emp_id) = upper(l_raw)
                                 order by case when nvl(e.status, 0) = 1 then 0 else 1 end,
                                          e.upd_date desc nulls last, e.id desc
                               )
                         where rownum = 1;
                    end if;
                exception
                    when no_data_found then
                        l_label := nvl(l_raw, 'Unassigned Employee');
                end;
            when 'ROLE' then
                begin
                    select role_name
                      into l_label
                      from df_role
                     where role_code = upper(p_actor_id)
                       and rownum = 1;
                exception
                    when no_data_found then
                        l_label := nvl(p_actor_id, 'Unassigned Role');
                end;
            when 'DEPT_HEAD'        then l_label := 'Department Head';
            when 'ITEM_EXPERT'      then l_label := 'Item Expert';
            when 'CONCERNED_ED'     then l_label := 'Concerned ED';
            when 'DOCUMENT_CREATOR' then l_label := 'Document Creator';
            else l_label := initcap(replace(p_actor_type, '_', ' '));
        end case;
        return l_label;
    end fmt_actor_label;

    procedure emit_clob(p_clob in clob) is
        l_len    pls_integer := nvl(dbms_lob.getlength(p_clob), 0);
        l_offset pls_integer := 1;
        l_chunk  pls_integer := 8000;
    begin
        while l_offset <= l_len loop
            sys.htp.prn(dbms_lob.substr(p_clob, l_chunk, l_offset));
            l_offset := l_offset + l_chunk;
        end loop;
    end emit_clob;

    -- -------------------------------------------------------------------------
    -- Full Policy and Cumulative Ladder Validation
    -- -------------------------------------------------------------------------
    procedure validate_policy_and_ladder(p_rule_id in number) is
        l_rule       df_approval_rule%rowtype;
        l_overlap    number;
        l_bad        number;
        l_step_count number;
        l_last_limit number;
        l_collision  varchar2(400);
        l_item_cat   df_item.category_id%type;
    begin
        select *
          into l_rule
          from df_approval_rule
         where rule_id = p_rule_id;

        if trim(l_rule.rule_name) is null then
            raise_application_error(-20110, 'Rule Name is required.');
        end if;
        if l_rule.min_amount is null or l_rule.min_amount < 0 then
            raise_application_error(-20111, 'Minimum Amount must be zero or greater.');
        end if;
        if l_rule.max_amount is not null and l_rule.max_amount < l_rule.min_amount then
            raise_application_error(-20112, 'Maximum Amount cannot be less than Minimum Amount.');
        end if;
        if l_rule.priority_no is null or l_rule.priority_no < 1 then
            raise_application_error(-20113, 'Priority Number must be at least 1.');
        end if;
        if l_rule.effective_from is null then
            raise_application_error(-20114, 'Effective From date is required.');
        end if;
        if l_rule.effective_to is not null and l_rule.effective_to < l_rule.effective_from then
            raise_application_error(-20115, 'Effective To cannot be earlier than Effective From.');
        end if;

        if l_rule.item_id is not null and l_rule.item_category_id is not null then
            begin
                select category_id into l_item_cat from df_item where item_id = l_rule.item_id;
            exception
                when no_data_found then
                    raise_application_error(-20116, 'Selected item does not exist.');
            end;
            if l_item_cat is not null and l_item_cat <> l_rule.item_category_id then
                raise_application_error(-20117, 'Selected Item does not belong to the selected Item Category.');
            end if;
        end if;

        -- Prevent ambiguous active rules with same workflow, exact scope, overlapping amount and dates
        if l_rule.active_yn = 'Y' then
            select count(*)
              into l_overlap
              from df_approval_rule x
             where x.rule_id <> l_rule.rule_id
               and x.workflow_id = l_rule.workflow_id
               and x.active_yn = 'Y'
               and nvl(x.company_id, -1) = nvl(l_rule.company_id, -1)
               and nvl(x.unit_id, -1) = nvl(l_rule.unit_id, -1)
               and nvl(x.location_id, -1) = nvl(l_rule.location_id, -1)
               and nvl(x.item_category_id, -1) = nvl(l_rule.item_category_id, -1)
               and nvl(x.item_id, -1) = nvl(l_rule.item_id, -1)
               and nvl(x.max_amount, 1e125) >= l_rule.min_amount
               and nvl(l_rule.max_amount, 1e125) >= x.min_amount
               and nvl(x.effective_to, date '2999-12-31') >= l_rule.effective_from
               and nvl(l_rule.effective_to, date '2999-12-31') >= x.effective_from;

            if l_overlap > 0 then
                raise_application_error(-20118,
                    'Another active approval policy already covers the same workflow, exact scope, overlapping amount range, and effective dates.');
            end if;
        end if;

        -- Check step number collisions with active fixed workflow steps
        select listagg(to_char(rs.step_no), ', ') within group (order by rs.step_no)
          into l_collision
          from df_approval_rule_step rs
          join df_workflow_step ws
            on ws.workflow_id = l_rule.workflow_id
           and ws.step_no = rs.step_no
           and ws.active_yn = 'Y'
         where rs.rule_id = p_rule_id
           and rs.active_yn = 'Y';

        if l_collision is not null then
            raise_application_error(-20119,
                'Approval step number(s) ' || l_collision ||
                ' conflict with fixed workflow step numbers. Use higher step numbers (e.g. 40, 50, 60).');
        end if;

        -- Cumulative approval ladder rules
        select count(*),
               max(approval_limit) keep (dense_rank last order by step_no)
          into l_step_count, l_last_limit
          from df_approval_rule_step
         where rule_id = p_rule_id
           and active_yn = 'Y';

        select count(*)
          into l_bad
          from (
                select step_no,
                       approval_limit,
                       lag(approval_limit) over (order by step_no) previous_limit,
                       max(step_no) over () last_step
                  from df_approval_rule_step
                 where rule_id = p_rule_id
                   and active_yn = 'Y'
               )
         where (step_no <> last_step and approval_limit is null)
            or (previous_limit is not null
                and approval_limit is not null
                and approval_limit <= previous_limit);

        if l_bad > 0 then
            raise_application_error(-20090,
                'Approval ceilings must strictly increase; only the final active step may be Unlimited.');
        end if;

        if l_rule.active_yn = 'Y' and l_step_count = 0 then
            raise_application_error(-20091,
                'An active approval policy requires at least one active step in the ladder.');
        end if;

        if l_step_count > 0 and l_rule.max_amount is null and l_last_limit is not null then
            raise_application_error(-20092,
                'An open-ended policy (blank Max Amount) requires an Unlimited final approval step.');
        end if;

        if l_step_count > 0
           and l_rule.max_amount is not null
           and l_last_limit is not null
           and l_last_limit < l_rule.max_amount then
            raise_application_error(-20093,
                'The final approval ceiling (' || fmt_amount(l_last_limit) ||
                ') must cover the policy Maximum Amount (' || fmt_amount(l_rule.max_amount) || ').');
        end if;
    end validate_policy_and_ladder;

    -- -------------------------------------------------------------------------
    -- Page 108 Bootstrap JSON Data Provider
    -- -------------------------------------------------------------------------
    function get_editor_bootstrap_json(p_rule_id in number default null) return clob is
        l_rule      df_approval_rule%rowtype;
        l_is_edit   boolean := false;
        l_type_id   number := null;
        l_list_url  varchar2(4000);
        l_json_clob clob;
    begin
        l_list_url := apex_page.get_url(p_page => 106);

        if p_rule_id is not null then
            begin
                select * into l_rule from df_approval_rule where rule_id = p_rule_id;
                l_is_edit := true;
                select type_id into l_type_id from df_workflow where workflow_id = l_rule.workflow_id;
            exception
                when no_data_found then
                    l_is_edit := false;
            end;
        end if;

        if not l_is_edit then
            l_rule.rule_id        := null;
            l_rule.approval_mode  := 'CUMULATIVE';
            l_rule.min_amount     := 0;
            l_rule.priority_no    := 100;
            l_rule.effective_from := trunc(sysdate);
            l_rule.active_yn      := 'N';
        end if;

        apex_json.initialize_clob_output;
        apex_json.open_object;
        apex_json.write('list_url',       l_list_url);
        apex_json.write('workflows_url',  apex_page.get_url(p_page => 109));
        apex_json.write('steps_url',      apex_page.get_url(p_page => 111));
        apex_json.write('preview_url',    apex_page.get_url(p_page => 113));
        apex_json.write('is_edit',        l_is_edit);
        apex_json.write('is_super_admin', pkg_df_security.is_super_admin = 'Y');

        -- Current Rule
        apex_json.open_object('rule');
        apex_json.write('rule_id', l_rule.rule_id);
        if l_is_edit then
            declare
                l_rule_tx number := 0;
            begin
                select count(*)
                  into l_rule_tx
                  from df_document_route dr
                  join df_approval_rule_step s on s.rule_step_id = dr.source_id
                 where dr.source_type = 'APPROVAL_RULE'
                   and s.rule_id = l_rule.rule_id;
                apex_json.write('tx_usage_count', l_rule_tx);
                apex_json.write('can_delete_yn', case when l_rule_tx = 0 then 'Y' else 'N' end);
            end;
        else
            apex_json.write('tx_usage_count', 0);
            apex_json.write('can_delete_yn', 'N');
        end if;
        apex_json.write('type_id', l_type_id);
        apex_json.write('workflow_id', l_rule.workflow_id);
        apex_json.write('rule_name', l_rule.rule_name);
        apex_json.write('approval_mode', nvl(l_rule.approval_mode, 'CUMULATIVE'));
        apex_json.write('company_id', l_rule.company_id);
        apex_json.write('company_code', l_rule.company_code);
        apex_json.write('unit_id', l_rule.unit_id);
        apex_json.write('unit_code', l_rule.unit_code);
        apex_json.write('location_id', l_rule.location_id);
        apex_json.write('location_code', l_rule.location_code);
        apex_json.write('item_category_id', l_rule.item_category_id);
        apex_json.write('item_category_code', l_rule.item_category_code);
        apex_json.write('item_id', l_rule.item_id);
        apex_json.write('min_amount', l_rule.min_amount);
        apex_json.write('max_amount', l_rule.max_amount);
        apex_json.write('priority_no', l_rule.priority_no);
        apex_json.write('effective_from', to_char(l_rule.effective_from, 'YYYY-MM-DD'));
        apex_json.write('effective_to', to_char(l_rule.effective_to, 'YYYY-MM-DD'));
        apex_json.write('active_yn', l_rule.active_yn);
        apex_json.close_object;

        -- Ladder Steps
        apex_json.open_array('steps');
        if l_is_edit then
            write_steps_json(l_rule.rule_id);
        end if;
        apex_json.close_array;

        -- Document Types
        apex_json.open_array('doc_types');
        for dt in (
            select type_id, type_code, type_name, is_purchase_yn
              from df_document_type
             where active_yn = 'Y' or type_id = l_type_id
             order by case when is_purchase_yn = 'Y' then 0 else 1 end, type_name
        ) loop
            apex_json.open_object;
            apex_json.write('id', dt.type_id);
            apex_json.write('code', dt.type_code);
            apex_json.write('name', dt.type_name);
            apex_json.write('is_purchase_yn', dt.is_purchase_yn);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Workflows and Fixed Steps
        apex_json.open_array('workflows');
        for w in (
            select workflow_id, workflow_code, workflow_name, type_id, version_no
              from df_workflow
             where active_yn = 'Y' or workflow_id = l_rule.workflow_id
             order by workflow_name, version_no desc
        ) loop
            apex_json.open_object;
            apex_json.write('id', w.workflow_id);
            apex_json.write('code', w.workflow_code);
            apex_json.write('name', w.workflow_name);
            apex_json.write('type_id', w.type_id);
            apex_json.write('version_no', w.version_no);
            apex_json.open_array('fixed_steps');
            write_workflow_context_json(w.workflow_id);
            apex_json.close_array;
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Roles (returns ROLE_CODE for DF_APPROVAL_RULE_STEP.ACTOR_ID)
        apex_json.open_array('roles');
        for ro in (
            select role_code, role_name
              from df_role
             where active_yn = 'Y'
                or role_code in (
                    select upper(actor_id)
                      from df_approval_rule_step
                     where rule_id = l_rule.rule_id
                       and actor_type = 'ROLE'
                )
             order by role_name
        ) loop
            apex_json.open_object;
            apex_json.write('code', ro.role_code);
            apex_json.write('name', ro.role_name);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Initial Employees (referenced + first 60 active directly from EMPLOYEES; live search handles larger sets)
        apex_json.open_array('employees');
        for emp in (
            select employee_id,
                   max(employee_code) employee_code,
                   max(employee_name) emp_name,
                   min(ord) sort_ord
              from (
                    select e.id employee_id,
                           upper(e.emp_id) employee_code,
                           trim(e.f_name || ' ' || e.l_name) employee_name,
                           0 ord
                      from employees e
                     where e.id in (
                           select actor_emp_id
                             from df_approval_rule_step
                            where rule_id = l_rule.rule_id
                              and actor_type = 'EMPLOYEE'
                              and actor_emp_id is not null
                     )
                    union all
                    select e.id employee_id,
                           upper(e.emp_id) employee_code,
                           trim(e.f_name || ' ' || e.l_name) employee_name,
                           1 ord
                      from employees e
                     where nvl(e.status, 0) = 1
                       and rownum <= 60
                   )
             group by employee_id
             order by sort_ord, emp_name
        ) loop
            apex_json.open_object;
            apex_json.write('id',   emp.employee_id);
            apex_json.write('code', nvl(emp.employee_code, to_char(emp.employee_id)));
            apex_json.write('name', emp.emp_name);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Organization LOVs (sourced from COMPANY and BRANCH_DEPO master tables)
        apex_json.open_array('companies');
        for c in (
            select company_id, company_code, display_label
              from v_df_company
             order by display_label, company_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    c.company_id);
            apex_json.write('code',  c.company_code);
            apex_json.write('label', c.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('units');
        for u in (
            select branch_depo_id, branch_code, display_label
              from v_df_branch_depo
             order by is_depo, display_label, branch_depo_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    u.branch_depo_id);
            apex_json.write('code',  u.branch_code);
            apex_json.write('label', u.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('locations');
        for l in (
            select branch_depo_id, branch_code, display_label
              from v_df_branch_depo
             order by is_depo, display_label, branch_depo_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    l.branch_depo_id);
            apex_json.write('code',  l.branch_code);
            apex_json.write('label', l.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Item Categories
        apex_json.open_array('categories');
        for cat in (
            select category_id, max(category_code) category_code
              from (
                    select category_id, category_code from df_item where category_id is not null
                    union all
                    select l_rule.item_category_id, l_rule.item_category_code
                      from dual where l_rule.item_category_id is not null
                   )
             group by category_id
             order by category_id
        ) loop
            apex_json.open_object;
            apex_json.write('id', cat.category_id);
            apex_json.write('code', cat.category_code);
            apex_json.write('label', case when cat.category_code is not null
                                          then cat.category_code || ' (' || cat.category_id || ')'
                                          else 'Category ' || cat.category_id end);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Items (up to 500 active + currently selected item)
        apex_json.open_array('items');
        for it in (
            select item_id, item_code, item_name, category_id
              from (
                    select item_id, item_code, item_name, category_id
                      from df_item
                     where active_yn = 'Y' or item_id = l_rule.item_id
                     order by case when item_id = l_rule.item_id then 0 else 1 end, item_name
                   )
             where rownum <= 500
        ) loop
            apex_json.open_object;
            apex_json.write('id', it.item_id);
            apex_json.write('code', it.item_code);
            apex_json.write('name', it.item_name);
            apex_json.write('category_id', it.category_id);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.close_object;
        l_json_clob := replace(apex_json.get_clob_output, '</', '<\/');
        apex_json.free_output;
        return l_json_clob;
    end get_editor_bootstrap_json;

    -- -------------------------------------------------------------------------
    -- Transactional Business Operations
    -- -------------------------------------------------------------------------
    procedure toggle_rule_active(
        p_rule_id   in number,
        p_target_yn in varchar2
    ) is
        l_target varchar2(1) := upper(trim(p_target_yn));
    begin
        savepoint sp_toggle_rule;

        if p_rule_id is null or l_target not in ('Y', 'N') then
            raise_application_error(-20120, 'Invalid policy toggle parameters.');
        end if;

        update df_approval_rule
           set active_yn = l_target
         where rule_id = p_rule_id;

        if sql%rowcount = 0 then
            raise_application_error(-20121, 'Approval policy not found.');
        end if;

        if l_target = 'Y' then
            validate_policy_and_ladder(p_rule_id);
        end if;
    exception
        when others then
            rollback to sp_toggle_rule;
            raise;
    end toggle_rule_active;

    procedure clone_rule(
        p_source_rule_id in  number,
        p_new_rule_id    out number
    ) is
        l_src      df_approval_rule%rowtype;
        l_app_user varchar2(255) := coalesce(sys_context('APEX$SESSION', 'APP_USER'), user);
    begin
        savepoint sp_clone_rule;

        if p_source_rule_id is null then
            raise_application_error(-20122, 'Source policy ID is required.');
        end if;

        begin
            select *
              into l_src
              from df_approval_rule
             where rule_id = p_source_rule_id;
        exception
            when no_data_found then
                raise_application_error(-20123, 'Source approval policy was not found.');
        end;

        insert into df_approval_rule (
            workflow_id, rule_name, approval_mode,
            company_id, company_code, unit_id, unit_code,
            location_id, location_code, item_category_id, item_category_code,
            item_id, min_amount, max_amount, priority_no,
            effective_from, effective_to, active_yn, created_by
        ) values (
            l_src.workflow_id,
            substr(l_src.rule_name, 1, 140) || ' (Copy)',
            'CUMULATIVE',
            l_src.company_id, l_src.company_code, l_src.unit_id, l_src.unit_code,
            l_src.location_id, l_src.location_code, l_src.item_category_id, l_src.item_category_code,
            l_src.item_id, l_src.min_amount, l_src.max_amount, l_src.priority_no,
            trunc(sysdate), null, 'N', l_app_user
        ) returning rule_id into p_new_rule_id;

        insert into df_approval_rule_step (
            rule_id, step_no, step_name, actor_type, actor_id, actor_emp_id,
            action_required, approval_limit,
            can_review_yn, can_return_yn, can_reject_yn, active_yn
        )
        select p_new_rule_id, step_no, step_name, actor_type, actor_id, actor_emp_id,
               action_required, approval_limit,
               can_review_yn, can_return_yn, can_reject_yn, active_yn
          from df_approval_rule_step
         where rule_id = p_source_rule_id;
    exception
        when others then
            rollback to sp_clone_rule;
            raise;
    end clone_rule;

    procedure delete_rule(
        p_rule_id in number,
        p_emp_id  in number default null
    ) is
        l_name    df_approval_rule.rule_name%type;
        l_tx_cnt  number;
        l_started boolean := false;
    begin
        savepoint sp_delete_rule;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete approval policies');
        l_started := true;

        if p_rule_id is null then
            raise_application_error(-20124, 'Approval policy ID is required.');
        end if;

        begin
            select rule_name
              into l_name
              from df_approval_rule
             where rule_id = p_rule_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20121, 'Approval policy not found.');
        end;

        select count(*)
          into l_tx_cnt
          from df_document_route dr
          join df_approval_rule_step s on s.rule_step_id = dr.source_id
         where dr.source_type = 'APPROVAL_RULE'
           and s.rule_id = p_rule_id;

        if l_tx_cnt > 0 then
            raise_application_error(-20125,
                'Cannot delete approval policy "' || l_name || '" because ' || l_tx_cnt ||
                ' document route transaction(s) reference its steps. Deactivate it instead.');
        end if;

        delete from df_approval_rule_step where rule_id = p_rule_id;
        delete from df_approval_rule where rule_id = p_rule_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_delete_rule;
            raise;
    end delete_rule;

    procedure delete_rule_step(
        p_rule_step_id in number,
        p_emp_id       in number default null
    ) is
        l_rule_id   number;
        l_step_name df_approval_rule_step.step_name%type;
        l_tx_cnt    number;
        l_started   boolean := false;
    begin
        savepoint sp_delete_rule_step;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete approval policy steps');
        l_started := true;

        begin
            select rule_id, step_name
              into l_rule_id, l_step_name
              from df_approval_rule_step
             where rule_step_id = p_rule_step_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20126, 'Approval policy step not found.');
        end;

        select count(*)
          into l_tx_cnt
          from df_document_route dr
         where dr.source_type = 'APPROVAL_RULE'
           and dr.source_id = p_rule_step_id;

        if l_tx_cnt > 0 then
            raise_application_error(-20127,
                'Cannot delete approval step "' || l_step_name || '" because ' || l_tx_cnt ||
                ' document route transaction(s) reference it. Set it Inactive instead.');
        end if;

        delete from df_approval_rule_step where rule_step_id = p_rule_step_id;
        validate_policy_and_ladder(l_rule_id);

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_delete_rule_step;
            raise;
    end delete_rule_step;

    procedure save_policy_json(
        p_payload in  clob,
        p_rule_id out number
    ) is
        l_root        json_object_t;
        l_steps_arr   json_array_t;
        l_step_obj    json_object_t;

        l_rule_id     number;
        l_workflow_id number;
        l_rule_name   varchar2(150);
        l_company_id  number;
        l_company_cd  varchar2(30);
        l_unit_id     number;
        l_unit_cd     varchar2(30);
        l_location_id number;
        l_location_cd varchar2(30);
        l_cat_id      number;
        l_cat_code    varchar2(60);
        l_item_id     number;
        l_min_amount  number;
        l_max_amount  number;
        l_priority_no number;
        l_eff_from    date;
        l_eff_to      date;
        l_active_yn   varchar2(1);
        l_app_user    varchar2(255) := coalesce(sys_context('APEX$SESSION', 'APP_USER'), user);
        l_wf_exists   number;

        type t_id_map is table of pls_integer index by varchar2(40);
        l_keep_ids    t_id_map;

        l_step_id     number;
        l_step_no     number;
        l_step_name   varchar2(150);
        l_actor_type  varchar2(30);
        l_actor_id    varchar2(60);
        l_actor_emp_id number;
        l_action_req  varchar2(20);
        l_limit       number;
        l_can_rev     varchar2(1);
        l_can_ret     varchar2(1);
        l_can_rej     varchar2(1);
        l_step_act    varchar2(1);
        l_cnt         number;
    begin
        savepoint sp_save_policy;

        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20130, 'Empty request payload.');
        end if;

        l_root        := json_object_t.parse(p_payload);
        l_rule_id     := json_num(l_root, 'rule_id', 'Rule ID');
        l_workflow_id := json_num(l_root, 'workflow_id', 'Workflow');
        l_rule_name   := json_str(l_root, 'rule_name');
        l_company_id  := json_num(l_root, 'company_id', 'Company');
        l_unit_id     := json_num(l_root, 'unit_id', 'Unit');
        l_location_id := json_num(l_root, 'location_id', 'Location');
        l_cat_id      := json_num(l_root, 'item_category_id', 'Item Category');
        l_item_id     := json_num(l_root, 'item_id', 'Item');
        l_min_amount  := nvl(json_num(l_root, 'min_amount', 'Minimum Amount'), 0);
        l_max_amount  := json_num(l_root, 'max_amount', 'Maximum Amount');
        l_priority_no := nvl(json_num(l_root, 'priority_no', 'Priority No'), 100);
        l_eff_from    := nvl(json_date(l_root, 'effective_from', 'Effective From'), trunc(sysdate));
        l_eff_to      := json_date(l_root, 'effective_to', 'Effective To');
        l_active_yn   := case when upper(nvl(json_str(l_root, 'active_yn'), 'N')) = 'Y' then 'Y' else 'N' end;

        if l_rule_name is null then
            raise_application_error(-20131, 'Policy Name is required.');
        end if;
        if l_workflow_id is null then
            raise_application_error(-20132, 'Workflow is required.');
        end if;

        select count(*) into l_wf_exists from df_workflow where workflow_id = l_workflow_id;
        if l_wf_exists = 0 then
            raise_application_error(-20133, 'Selected Workflow does not exist.');
        end if;

        if l_cat_id is not null then
            select max(category_code) into l_cat_code from df_item where category_id = l_cat_id;
        end if;

        -- Resolve canonical organization display codes from COMPANY and BRANCH_DEPO
        if l_company_id is not null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30) into l_company_cd from company where id = l_company_id;
            exception when no_data_found then l_company_cd := null;
            end;
        end if;
        if l_unit_id is not null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30) into l_unit_cd from branch_depo where id = l_unit_id;
            exception when no_data_found then l_unit_cd := null;
            end;
        end if;
        if l_location_id is not null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30) into l_location_cd from branch_depo where id = l_location_id;
            exception when no_data_found then l_location_cd := null;
            end;
        end if;

        -- Insert or Update DF_APPROVAL_RULE header
        if l_rule_id is null then
            insert into df_approval_rule (
                workflow_id, rule_name, approval_mode,
                company_id, company_code, unit_id, unit_code, location_id, location_code,
                item_category_id, item_category_code, item_id,
                min_amount, max_amount, priority_no,
                effective_from, effective_to, active_yn, created_by
            ) values (
                l_workflow_id, l_rule_name, 'CUMULATIVE',
                l_company_id, l_company_cd, l_unit_id, l_unit_cd, l_location_id, l_location_cd,
                l_cat_id, l_cat_code, l_item_id,
                l_min_amount, l_max_amount, l_priority_no,
                l_eff_from, l_eff_to, l_active_yn, l_app_user
            ) returning rule_id into l_rule_id;
        else
            update df_approval_rule
               set workflow_id        = l_workflow_id,
                   rule_name          = l_rule_name,
                   approval_mode      = 'CUMULATIVE',
                   company_id         = l_company_id,
                   company_code       = l_company_cd,
                   unit_id            = l_unit_id,
                   unit_code          = l_unit_cd,
                   location_id        = l_location_id,
                   location_code      = l_location_cd,
                   item_category_id   = l_cat_id,
                   item_category_code = l_cat_code,
                   item_id            = l_item_id,
                   min_amount         = l_min_amount,
                   max_amount         = l_max_amount,
                   priority_no        = l_priority_no,
                   effective_from     = l_eff_from,
                   effective_to       = l_eff_to,
                   active_yn          = l_active_yn
             where rule_id = l_rule_id;

            if sql%rowcount = 0 then
                raise_application_error(-20134, 'Approval policy not found.');
            end if;
        end if;

        -- Upsert DF_APPROVAL_RULE_STEP ladder rows
        if l_root.has('steps') and not l_root.get('steps').is_null then
            l_steps_arr := l_root.get_array('steps');

            for i in 0 .. l_steps_arr.get_size - 1 loop
                l_step_obj := treat(l_steps_arr.get(i) as json_object_t);
                l_step_id  := json_num(l_step_obj, 'rule_step_id', 'Rule Step ID');
                if l_step_id is not null then
                    l_keep_ids(to_char(l_step_id)) := 1;
                end if;
            end loop;

            for old_s in (select rule_step_id, step_name from df_approval_rule_step where rule_id = l_rule_id) loop
                if not l_keep_ids.exists(to_char(old_s.rule_step_id)) then
                    pkg_df_security.assert_super_admin(p_action => 'delete saved approval policy steps');
                    select count(*)
                      into l_cnt
                      from df_document_route dr
                     where dr.source_type = 'APPROVAL_RULE'
                       and dr.source_id = old_s.rule_step_id;
                    if l_cnt > 0 then
                        raise_application_error(-20127,
                            'Cannot delete approval step "' || old_s.step_name || '" because ' || l_cnt ||
                            ' document route transaction(s) reference it. Uncheck Active instead.');
                    end if;
                    delete from df_approval_rule_step where rule_step_id = old_s.rule_step_id;
                end if;
            end loop;

            -- Shift step numbers temporarily so reordering never hits UNIQUE (rule_id, step_no)
            update df_approval_rule_step
               set step_no = step_no + 10000000
             where rule_id = l_rule_id;

            for i in 0 .. l_steps_arr.get_size - 1 loop
                l_step_obj   := treat(l_steps_arr.get(i) as json_object_t);
                l_step_id    := json_num(l_step_obj, 'rule_step_id', 'Step ID');
                l_step_no    := json_num(l_step_obj, 'step_no', 'Step Number');
                l_step_name  := json_str(l_step_obj, 'step_name');
                l_actor_type := upper(nvl(json_str(l_step_obj, 'actor_type'), 'ROLE'));
                l_actor_id   := upper(json_str(l_step_obj, 'actor_id'));
                l_action_req := upper(nvl(json_str(l_step_obj, 'action_required'), 'APPROVE'));
                l_limit      := json_num(l_step_obj, 'approval_limit', 'Approval Ceiling');
                l_can_rev    := case when upper(nvl(json_str(l_step_obj, 'can_review_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;
                l_can_ret    := case when upper(nvl(json_str(l_step_obj, 'can_return_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;
                l_can_rej    := case when upper(nvl(json_str(l_step_obj, 'can_reject_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;
                l_step_act   := case when upper(nvl(json_str(l_step_obj, 'active_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;

                if l_step_no is null or l_step_no < 1 then
                    raise_application_error(-20135, 'Every approval step must have a positive Step Number.');
                end if;
                if l_step_name is null then
                    raise_application_error(-20136, 'Step #' || l_step_no || ' requires a Step Name.');
                end if;
                if l_actor_type not in ('EMPLOYEE','ROLE','DEPT_HEAD','ITEM_EXPERT','CONCERNED_ED','DOCUMENT_CREATOR') then
                    raise_application_error(-20137, 'Unsupported Actor Type on Step #' || l_step_no || '.');
                end if;
                if l_action_req not in ('FORWARD','RECOMMEND','APPROVE') then
                    raise_application_error(-20138, 'Unsupported Action on Step #' || l_step_no || '.');
                end if;
                if l_limit is not null and l_limit < 0 then
                    raise_application_error(-20139, 'Approval Ceiling on Step #' || l_step_no || ' cannot be negative.');
                end if;

                l_actor_emp_id := null;
                if l_actor_type = 'ROLE' then
                    if l_actor_id is null then
                        raise_application_error(-20140, 'Step #' || l_step_no || ' (ROLE) requires selecting a Role.');
                    end if;
                    select count(*) into l_cnt from df_role where role_code = l_actor_id;
                    if l_cnt = 0 then
                        raise_application_error(-20141, 'Role "' || l_actor_id || '" on Step #' || l_step_no || ' does not exist.');
                    end if;
                elsif l_actor_type = 'EMPLOYEE' then
                    l_actor_emp_id := json_num(l_step_obj, 'actor_emp_id', 'Employee ID');
                    if l_actor_emp_id is null and l_actor_id is not null then
                        if regexp_like(l_actor_id, '^\d+$') then
                            l_actor_emp_id := to_number(l_actor_id);
                        else
                            begin
                                select e.id into l_actor_emp_id
                                  from employees e
                                 where upper(e.emp_id) = upper(l_actor_id)
                                   and nvl(e.status, 0) = 1
                                   and rownum = 1;
                            exception
                                when no_data_found then
                                    l_actor_emp_id := null;
                            end;
                        end if;
                    end if;
                    if l_actor_emp_id is null then
                        raise_application_error(-20142, 'Step #' || l_step_no || ' (EMPLOYEE) requires selecting an active Employee.');
                    end if;
                    select count(*) into l_cnt
                      from employees e
                     where e.id = l_actor_emp_id
                       and nvl(e.status, 0) = 1;
                    if l_cnt = 0 then
                        raise_application_error(-20143, 'Employee ID "' || l_actor_emp_id || '" on Step #' || l_step_no || ' is missing or inactive.');
                    end if;
                    l_actor_id := to_char(l_actor_emp_id);
                else
                    l_actor_id := null;
                    l_actor_emp_id := null;
                end if;

                if l_step_id is not null then
                    update df_approval_rule_step
                       set step_no         = l_step_no,
                           step_name       = l_step_name,
                           actor_type      = l_actor_type,
                           actor_id        = l_actor_id,
                           actor_emp_id    = l_actor_emp_id,
                           action_required = l_action_req,
                           approval_limit  = l_limit,
                           can_review_yn   = l_can_rev,
                           can_return_yn   = l_can_ret,
                           can_reject_yn   = l_can_rej,
                           active_yn       = l_step_act
                     where rule_step_id = l_step_id
                       and rule_id = l_rule_id;

                    if sql%rowcount = 0 then
                        insert into df_approval_rule_step (
                            rule_id, step_no, step_name, actor_type, actor_id, actor_emp_id,
                            action_required, approval_limit,
                            can_review_yn, can_return_yn, can_reject_yn, active_yn
                        ) values (
                            l_rule_id, l_step_no, l_step_name, l_actor_type, l_actor_id, l_actor_emp_id,
                            l_action_req, l_limit,
                            l_can_rev, l_can_ret, l_can_rej, l_step_act
                        );
                    end if;
                else
                    insert into df_approval_rule_step (
                        rule_id, step_no, step_name, actor_type, actor_id, actor_emp_id,
                        action_required, approval_limit,
                        can_review_yn, can_return_yn, can_reject_yn, active_yn
                    ) values (
                        l_rule_id, l_step_no, l_step_name, l_actor_type, l_actor_id, l_actor_emp_id,
                        l_action_req, l_limit,
                        l_can_rev, l_can_ret, l_can_rej, l_step_act
                    );
                end if;
            end loop;
        end if;

        validate_policy_and_ladder(l_rule_id);
        p_rule_id := l_rule_id;
    exception
        when dup_val_on_index then
            rollback to sp_save_policy;
            raise_application_error(-20144,
                'Duplicate Step Number detected in the approval ladder. Every step must have a unique number.');
        when others then
            rollback to sp_save_policy;
            raise;
    end save_policy_json;

    -- -------------------------------------------------------------------------
    -- JSON Array Writers (used by both bootstrap and AJAX callbacks)
    -- -------------------------------------------------------------------------
    procedure write_steps_json(p_rule_id in number) is
        l_eff_actor varchar2(60);
    begin
        for s in (
            select rule_step_id, step_no, step_name, actor_type, actor_id, actor_emp_id,
                   action_required, approval_limit,
                   can_review_yn, can_return_yn, can_reject_yn, active_yn,
                   (select count(*)
                      from df_document_route dr
                     where dr.source_type = 'APPROVAL_RULE'
                       and dr.source_id = rs.rule_step_id) tx_usage_count
              from df_approval_rule_step rs
             where rule_id = p_rule_id
             order by step_no
        ) loop
            l_eff_actor := case when s.actor_type = 'EMPLOYEE' then coalesce(to_char(s.actor_emp_id), s.actor_id) else s.actor_id end;
            apex_json.open_object;
            apex_json.write('rule_step_id', s.rule_step_id);
            apex_json.write('step_no', s.step_no);
            apex_json.write('step_name', s.step_name);
            apex_json.write('actor_type', s.actor_type);
            apex_json.write('actor_id', l_eff_actor);
            apex_json.write('actor_emp_id', s.actor_emp_id);
            apex_json.write('actor_label', fmt_actor_label(s.actor_type, l_eff_actor));
            apex_json.write('action_required', s.action_required);
            apex_json.write('approval_limit', s.approval_limit);
            apex_json.write('can_review_yn', s.can_review_yn);
            apex_json.write('can_return_yn', s.can_return_yn);
            apex_json.write('can_reject_yn', s.can_reject_yn);
            apex_json.write('active_yn', s.active_yn);
            apex_json.write('tx_usage_count', s.tx_usage_count);
            apex_json.write('can_delete_yn', case when s.tx_usage_count = 0 then 'Y' else 'N' end);
            apex_json.close_object;
        end loop;
    end write_steps_json;

    procedure write_employee_search_json(p_query in varchar2) is
        l_q varchar2(200) := upper(trim(p_query));
    begin
        for e in (
            select emp.id employee_id,
                   upper(emp.emp_id) emp_code,
                   trim(emp.f_name || ' ' || emp.l_name) employee_name,
                   trim(des.designation) designation_name
              from employees emp
              left join designations des on des.id = emp.desig_id
             where nvl(emp.status, 0) = 1
               and (l_q is null
                    or to_char(emp.id) = l_q
                    or upper(emp.emp_id) like '%' || l_q || '%'
                    or upper(trim(emp.f_name || ' ' || emp.l_name)) like '%' || l_q || '%'
                    or upper(nvl(des.designation, ' ')) like '%' || l_q || '%')
             order by case when upper(emp.emp_id) like l_q || '%' then 0 else 1 end,
                      trim(emp.f_name || ' ' || emp.l_name),
                      emp.id
             fetch first 30 rows only
        ) loop
            apex_json.open_object;
            apex_json.write('id',   e.employee_id);
            apex_json.write('code', nvl(e.emp_code, to_char(e.employee_id)));
            apex_json.write('name', e.employee_name || case when e.designation_name is not null then ' - ' || e.designation_name end);
            apex_json.close_object;
        end loop;
    end write_employee_search_json;

    procedure write_workflow_context_json(p_workflow_id in number) is
        l_eff_actor varchar2(60);
    begin
        for ws in (
            select step_no, step_name, step_type, actor_type, actor_id, actor_emp_id, action_required
              from df_workflow_step
             where workflow_id = p_workflow_id
               and active_yn = 'Y'
             order by step_no
        ) loop
            l_eff_actor := case when ws.actor_type = 'EMPLOYEE' then coalesce(to_char(ws.actor_emp_id), ws.actor_id) else ws.actor_id end;
            apex_json.open_object;
            apex_json.write('step_no', ws.step_no);
            apex_json.write('step_name', ws.step_name);
            apex_json.write('step_type', ws.step_type);
            apex_json.write('actor_type', ws.actor_type);
            apex_json.write('actor_label', fmt_actor_label(ws.actor_type, l_eff_actor));
            apex_json.write('action_required', ws.action_required);
            apex_json.close_object;
        end loop;
    end write_workflow_context_json;

end pkg_df_approval_rule_api;
/

-- =============================================================================
-- BEGIN: 15_workflow_api.sql
-- =============================================================================
-- =============================================================================
-- Workflow Master Data and Business Logic API (Oracle 19c / APEX 21.2 - Page 109)
-- Objects created:
--   1. V_DF_WORKFLOW_ADMIN  (admin view with specificity, status, step/rule/doc counts)
--   2. PKG_DF_WORKFLOW_API  (pure DB validation, JSON providers, atomic DML)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - UI markup lives in apex_page_109_workflow/p109_workflow_html.sql.
--   - AJAX callbacks live in apex_page_109_workflow/p109_workflow_ajax.sql.
--   - Styles live in apex_page_109_workflow/p109_workflow.css.
--   - Client JS lives in apex_page_109_workflow/p109_workflow_global.js
--     and apex_page_109_workflow/p109_workflow_init.js.
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace view v_df_workflow_admin as
select w.workflow_id,
       w.workflow_code,
       w.workflow_name,
       w.type_id,
       dt.type_code,
       dt.type_name,
       dt.is_purchase_yn,
       w.company_id,
       coalesce(w.company_code, trim(co.code)) company_code,
       w.unit_id,
       coalesce(w.unit_code, trim(br.code)) unit_code,
       w.location_id,
       coalesce(w.location_code, trim(loc.code)) location_code,
       w.department_id,
       coalesce(w.department_code, trim(dep.dept_name)) department_code,
       w.version_no,
       w.effective_from,
       w.effective_to,
       w.priority_no,
       w.active_yn,
       (case when w.company_id is not null then 1 else 0 end +
        case when w.unit_id is not null then 1 else 0 end +
        case when w.location_id is not null then 1 else 0 end +
        case when w.department_id is not null then 1 else 0 end) scope_specificity,
       case
           when w.company_id is null
            and w.unit_id is null
            and w.location_id is null
            and w.department_id is null
           then 'Global (All Scopes)'
           else ltrim(
               case when w.company_id is not null
                    then ' / Co:' || coalesce(trim(co.code), w.company_code, trim(co.name), to_char(w.company_id)) end ||
               case when w.unit_id is not null
                    then ' / Br:' || coalesce(trim(br.name), trim(br.code), w.unit_code, to_char(w.unit_id)) end ||
               case when w.location_id is not null
                    then ' / Loc:' || coalesce(trim(loc.name), trim(loc.code), w.location_code, to_char(w.location_id)) end ||
               case when w.department_id is not null
                    then ' / Dept:' || coalesce(trim(dep.dept_name), w.department_code, to_char(w.department_id)) end,
               ' /')
       end scope_summary,
       case
           when w.active_yn = 'N' then 'INACTIVE'
           when trunc(sysdate) < w.effective_from then 'FUTURE'
           when w.effective_to is not null and trunc(sysdate) > w.effective_to then 'EXPIRED'
           else 'CURRENT'
       end effective_status,
       (select count(*)
          from df_workflow_step s
         where s.workflow_id = w.workflow_id
           and s.active_yn = 'Y') active_step_count,
       (select count(*)
          from df_workflow_step s
         where s.workflow_id = w.workflow_id) total_step_count,
       (select count(*)
          from df_approval_rule r
         where r.workflow_id = w.workflow_id
           and r.active_yn = 'Y') active_rule_count,
       (select count(*)
          from df_approval_rule r
         where r.workflow_id = w.workflow_id) total_rule_count,
       (select count(*)
          from df_document d
         where d.workflow_id = w.workflow_id) document_count,
       (select count(*)
          from df_document_route dr
          join df_workflow_step s on s.step_id = dr.source_id
         where dr.source_type = 'WORKFLOW_STEP'
           and s.workflow_id = w.workflow_id) route_usage_count,
       case
           when exists (select 1 from df_document d where d.workflow_id = w.workflow_id)
             or exists (select 1 from df_approval_rule r where r.workflow_id = w.workflow_id)
             or exists (select 1 from df_document_route dr
                          join df_workflow_step s on s.step_id = dr.source_id
                         where dr.source_type = 'WORKFLOW_STEP'
                           and s.workflow_id = w.workflow_id)
           then 'N'
           else 'Y'
       end can_delete_yn,
       w.created_by,
       w.created_at
  from df_workflow w
  join df_document_type dt on dt.type_id = w.type_id
  left join company co on co.id = w.company_id
  left join branch_depo br on br.id = w.unit_id
  left join branch_depo loc on loc.id = w.location_id
  left join departments dep on dep.id = w.department_id;

create or replace package pkg_df_workflow_api authid definer as
    -- Display formatting helper for step actor badges
    function fmt_actor_label(p_actor_type in varchar2, p_actor_id in varchar2) return varchar2;

    -- Server-side workflow validation (dates, priority, code format, scope overlap)
    procedure validate_workflow(p_workflow_id in number);

    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN (for JSON script blocks)
    procedure emit_clob(p_clob in clob);

    -- Page 109 initial bootstrap JSON (KPIs, workflows with step previews, LOVs)
    function get_page_bootstrap_json return clob;

    -- JSON writers for APEX Ajax Callbacks
    procedure write_workflow_list_json;
    procedure write_workflow_detail_json(p_workflow_id in number);

    -- Transactional business operations (called from APEX Ajax Callbacks)
    procedure save_workflow_json(
        p_payload     in  clob,
        p_workflow_id out number
    );

    procedure toggle_workflow_active(
        p_workflow_id in number,
        p_target_yn   in varchar2
    );

    procedure create_new_version(
        p_source_workflow_id in  number,
        p_copy_steps_yn      in  varchar2 default 'Y',
        p_new_workflow_id    out number
    );

    procedure delete_workflow(
        p_workflow_id in number,
        p_emp_id      in number default null
    );
end pkg_df_workflow_api;
/

create or replace package body pkg_df_workflow_api as

    -- -------------------------------------------------------------------------
    -- Internal JSON parsing helpers (Oracle 19c JSON_OBJECT_T)
    -- -------------------------------------------------------------------------
    function json_str(p_obj in json_object_t, p_key in varchar2) return varchar2 is
        l_elem json_element_t;
    begin
        if not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_string then
            return trim(p_obj.get_string(p_key));
        end if;
        return trim(l_elem.to_string);
    end json_str;

    function json_num(
        p_obj        in json_object_t,
        p_key        in varchar2,
        p_field_name in varchar2
    ) return number is
        l_elem json_element_t;
        l_raw  varchar2(200);
    begin
        if not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_number then
            return p_obj.get_number(p_key);
        end if;
        l_raw := trim(replace(p_obj.get_string(p_key), ',', ''));
        if l_raw is null then
            return null;
        end if;
        return to_number(l_raw, '999999999999999999999999D9999999999', 'NLS_NUMERIC_CHARACTERS=''.,''');
    exception
        when value_error then
            begin
                return to_number(l_raw);
            exception
                when value_error then
                    raise_application_error(-20201, p_field_name || ' must be a valid number.');
            end;
    end json_num;

    function json_date(
        p_obj        in json_object_t,
        p_key        in varchar2,
        p_field_name in varchar2
    ) return date is
        l_raw varchar2(50);
    begin
        l_raw := json_str(p_obj, p_key);
        if l_raw is null then
            return null;
        end if;
        return to_date(substr(l_raw, 1, 10), 'YYYY-MM-DD');
    exception
        when others then
            raise_application_error(-20202, p_field_name || ' must be a valid date (YYYY-MM-DD).');
    end json_date;

    -- -------------------------------------------------------------------------
    -- Formatting and CLOB Streaming Helpers
    -- -------------------------------------------------------------------------
    function fmt_actor_label(p_actor_type in varchar2, p_actor_id in varchar2) return varchar2 is
        l_label varchar2(300);
        l_raw   varchar2(60) := trim(p_actor_id);
    begin
        case p_actor_type
            when 'EMPLOYEE' then
                begin
                    if regexp_like(l_raw, '^\d+$') then
                        select trim(e.f_name || ' ' || e.l_name) ||
                               case when e.emp_id is not null then ' (' || upper(e.emp_id) || ')' end
                          into l_label
                          from employees e
                         where e.id = to_number(l_raw);
                    else
                        select lbl into l_label
                          from (
                                select trim(e.f_name || ' ' || e.l_name) || ' (' || upper(e.emp_id) || ')' lbl
                                  from employees e
                                 where upper(e.emp_id) = upper(l_raw)
                                 order by case when nvl(e.status, 0) = 1 then 0 else 1 end,
                                          e.upd_date desc nulls last, e.id desc
                               )
                         where rownum = 1;
                    end if;
                exception
                    when no_data_found then
                        l_label := nvl(l_raw, 'Unassigned Employee');
                end;
            when 'ROLE' then
                begin
                    select role_name
                      into l_label
                      from df_role
                     where role_code = upper(p_actor_id)
                       and rownum = 1;
                exception
                    when no_data_found then
                        l_label := nvl(p_actor_id, 'Unassigned Role');
                end;
            when 'DEPT_HEAD'        then l_label := 'Department Head';
            when 'ITEM_EXPERT'      then l_label := 'Item Expert';
            when 'CONCERNED_ED'     then l_label := 'Concerned ED';
            when 'DOCUMENT_CREATOR' then l_label := 'Document Creator';
            else l_label := initcap(replace(p_actor_type, '_', ' '));
        end case;
        return l_label;
    end fmt_actor_label;

    procedure emit_clob(p_clob in clob) is
        l_len    pls_integer := nvl(dbms_lob.getlength(p_clob), 0);
        l_offset pls_integer := 1;
        l_chunk  pls_integer := 8000;
    begin
        while l_offset <= l_len loop
            sys.htp.prn(dbms_lob.substr(p_clob, l_chunk, l_offset));
            l_offset := l_offset + l_chunk;
        end loop;
    end emit_clob;

    -- -------------------------------------------------------------------------
    -- Internal JSON writer for a single workflow's steps
    -- -------------------------------------------------------------------------
    procedure write_steps_array(p_workflow_id in number) is
        l_eff_actor varchar2(60);
    begin
        apex_json.open_array('steps');
        for s in (
            select step_id, step_no, step_name, step_type, actor_type, actor_id, actor_emp_id,
                   action_required, mandatory_yn, can_review_yn, can_return_yn,
                   can_reject_yn, active_yn,
                   (select count(*)
                      from df_workflow_condition c
                     where c.step_id = s.step_id
                       and c.active_yn = 'Y') condition_count
              from df_workflow_step s
             where s.workflow_id = p_workflow_id
             order by s.step_no
        ) loop
            l_eff_actor := case when s.actor_type = 'EMPLOYEE' then coalesce(to_char(s.actor_emp_id), s.actor_id) else s.actor_id end;
            apex_json.open_object;
            apex_json.write('step_id', s.step_id);
            apex_json.write('step_no', s.step_no);
            apex_json.write('step_name', s.step_name);
            apex_json.write('step_type', s.step_type);
            apex_json.write('actor_type', s.actor_type);
            apex_json.write('actor_id', l_eff_actor);
            apex_json.write('actor_emp_id', s.actor_emp_id);
            apex_json.write('actor_label', fmt_actor_label(s.actor_type, l_eff_actor));
            apex_json.write('action_required', s.action_required);
            apex_json.write('mandatory_yn', s.mandatory_yn);
            apex_json.write('can_review_yn', s.can_review_yn);
            apex_json.write('can_return_yn', s.can_return_yn);
            apex_json.write('can_reject_yn', s.can_reject_yn);
            apex_json.write('active_yn', s.active_yn);
            apex_json.write('condition_count', s.condition_count);
            apex_json.close_object;
        end loop;
        apex_json.close_array;
    end write_steps_array;

    -- -------------------------------------------------------------------------
    -- Internal JSON writer for a single workflow row from V_DF_WORKFLOW_ADMIN
    -- -------------------------------------------------------------------------
    procedure write_workflow_fields(
        p_rec           in v_df_workflow_admin%rowtype,
        p_include_rules in boolean default false
    ) is
    begin
        apex_json.write('workflow_id', p_rec.workflow_id);
        apex_json.write('workflow_code', p_rec.workflow_code);
        apex_json.write('workflow_name', p_rec.workflow_name);
        apex_json.write('type_id', p_rec.type_id);
        apex_json.write('type_code', p_rec.type_code);
        apex_json.write('type_name', p_rec.type_name);
        apex_json.write('is_purchase_yn', p_rec.is_purchase_yn);
        apex_json.write('company_id', p_rec.company_id);
        apex_json.write('company_code', p_rec.company_code);
        apex_json.write('unit_id', p_rec.unit_id);
        apex_json.write('unit_code', p_rec.unit_code);
        apex_json.write('location_id', p_rec.location_id);
        apex_json.write('location_code', p_rec.location_code);
        apex_json.write('department_id', p_rec.department_id);
        apex_json.write('department_code', p_rec.department_code);
        apex_json.write('version_no', p_rec.version_no);
        apex_json.write('effective_from', to_char(p_rec.effective_from, 'YYYY-MM-DD'));
        apex_json.write('effective_to', to_char(p_rec.effective_to, 'YYYY-MM-DD'));
        apex_json.write('effective_from_disp', to_char(p_rec.effective_from, 'DD-Mon-YYYY'));
        apex_json.write('effective_to_disp', case when p_rec.effective_to is null then 'Open-ended'
                                                  else to_char(p_rec.effective_to, 'DD-Mon-YYYY') end);
        apex_json.write('priority_no', p_rec.priority_no);
        apex_json.write('active_yn', p_rec.active_yn);
        apex_json.write('scope_specificity', p_rec.scope_specificity);
        apex_json.write('scope_summary', p_rec.scope_summary);
        apex_json.write('effective_status', p_rec.effective_status);
        apex_json.write('active_step_count', p_rec.active_step_count);
        apex_json.write('total_step_count', p_rec.total_step_count);
        apex_json.write('active_rule_count', p_rec.active_rule_count);
        apex_json.write('total_rule_count', p_rec.total_rule_count);
        apex_json.write('document_count', p_rec.document_count);
        apex_json.write('route_usage_count', p_rec.route_usage_count);
        apex_json.write('can_delete_yn', p_rec.can_delete_yn);
        apex_json.write('created_by', p_rec.created_by);
        apex_json.write('created_at', to_char(p_rec.created_at, 'DD-Mon-YYYY HH24:MI'));
        apex_json.write('steps_url',
            apex_page.get_url(
                p_page        => 111,
                p_clear_cache => '111',
                p_items       => 'P111_WORKFLOW_ID',
                p_values      => to_char(p_rec.workflow_id)
            ));
        apex_json.write('new_policy_url',
            apex_page.get_url(p_page => 108, p_clear_cache => '108') || '#wf=' || p_rec.workflow_id);

        write_steps_array(p_rec.workflow_id);

        if p_include_rules then
            apex_json.open_array('approval_rules');
            for r in (
                select rule_id, rule_name, min_amount, max_amount, active_yn
                  from df_approval_rule
                 where workflow_id = p_rec.workflow_id
                 order by active_yn desc, priority_no, rule_id
            ) loop
                apex_json.open_object;
                apex_json.write('rule_id', r.rule_id);
                apex_json.write('rule_name', r.rule_name);
                apex_json.write('min_amount', r.min_amount);
                apex_json.write('max_amount', r.max_amount);
                apex_json.write('active_yn', r.active_yn);
                apex_json.close_object;
            end loop;
            apex_json.close_array;
        end if;
    end write_workflow_fields;

    procedure write_workflow_row(
        p_rec           in v_df_workflow_admin%rowtype,
        p_include_rules in boolean default false
    ) is
    begin
        apex_json.open_object;
        write_workflow_fields(p_rec, p_include_rules);
        apex_json.close_object;
    end write_workflow_row;

    -- -------------------------------------------------------------------------
    -- Full Server-Side Workflow Validation
    -- -------------------------------------------------------------------------
    procedure validate_workflow(p_workflow_id in number) is
        l_wf         df_workflow%rowtype;
        l_type_cnt   number;
        l_overlap    number;
        l_same_code  number;
    begin
        select *
          into l_wf
          from df_workflow
         where workflow_id = p_workflow_id;

        if trim(l_wf.workflow_code) is null then
            raise_application_error(-20210, 'Workflow Code is required.');
        end if;
        if not regexp_like(l_wf.workflow_code, '^[A-Z0-9][A-Z0-9_-]{1,39}$') then
            raise_application_error(-20211,
                'Workflow Code must be 2-40 characters using uppercase letters, digits, underscore (_), or hyphen (-).');
        end if;
        if trim(l_wf.workflow_name) is null then
            raise_application_error(-20212, 'Workflow Name is required.');
        end if;
        if l_wf.version_no is null or l_wf.version_no < 1 or l_wf.version_no <> trunc(l_wf.version_no) then
            raise_application_error(-20213, 'Version Number must be a positive whole number.');
        end if;
        if l_wf.priority_no is null or l_wf.priority_no < 1 then
            raise_application_error(-20214, 'Priority Number must be at least 1.');
        end if;
        if l_wf.effective_from is null then
            raise_application_error(-20215, 'Effective From date is required.');
        end if;
        if l_wf.effective_to is not null and l_wf.effective_to < l_wf.effective_from then
            raise_application_error(-20216, 'Effective To cannot be earlier than Effective From.');
        end if;
        if l_wf.active_yn not in ('Y', 'N') then
            raise_application_error(-20217, 'Active flag must be Y or N.');
        end if;

        select count(*)
          into l_type_cnt
          from df_document_type
         where type_id = l_wf.type_id;

        if l_type_cnt = 0 then
            raise_application_error(-20218, 'Selected Document Type does not exist.');
        end if;

        -- Prevent overlapping active versions of the same workflow code
        if l_wf.active_yn = 'Y' then
            select count(*)
              into l_same_code
              from df_workflow x
             where x.workflow_id <> l_wf.workflow_id
               and upper(x.workflow_code) = upper(l_wf.workflow_code)
               and x.active_yn = 'Y'
               and nvl(x.effective_to, date '2999-12-31') >= l_wf.effective_from
               and nvl(l_wf.effective_to, date '2999-12-31') >= x.effective_from;

            if l_same_code > 0 then
                raise_application_error(-20219,
                    'Another active version of workflow code "' || l_wf.workflow_code ||
                    '" overlaps these effective dates. Deactivate or end-date the older version first.');
            end if;

            -- Prevent ambiguous active workflows with identical type, exact scope, same priority, and overlapping dates
            select count(*)
              into l_overlap
              from df_workflow x
             where x.workflow_id <> l_wf.workflow_id
               and x.type_id = l_wf.type_id
               and x.active_yn = 'Y'
               and nvl(x.company_id, -1) = nvl(l_wf.company_id, -1)
               and nvl(x.unit_id, -1) = nvl(l_wf.unit_id, -1)
               and nvl(x.location_id, -1) = nvl(l_wf.location_id, -1)
               and nvl(x.department_id, -1) = nvl(l_wf.department_id, -1)
               and x.priority_no = l_wf.priority_no
               and nvl(x.effective_to, date '2999-12-31') >= l_wf.effective_from
               and nvl(l_wf.effective_to, date '2999-12-31') >= x.effective_from;

            if l_overlap > 0 then
                raise_application_error(-20220,
                    'Another active workflow already covers the same Document Type, exact organizational scope, priority, and overlapping dates.');
            end if;
        end if;
    exception
        when no_data_found then
            raise_application_error(-20221, 'Workflow not found: ' || p_workflow_id);
    end validate_workflow;

    -- -------------------------------------------------------------------------
    -- JSON Writers for Workflows List and Single Detail
    -- -------------------------------------------------------------------------
    procedure write_workflow_list_json is
        l_total    number := 0;
        l_current  number := 0;
        l_inactive number := 0;
        l_types    number := 0;
    begin
        select count(*),
               count(case when effective_status = 'CURRENT' then 1 end),
               count(case when effective_status = 'INACTIVE' then 1 end),
               count(distinct case when effective_status = 'CURRENT' then type_id end)
          into l_total, l_current, l_inactive, l_types
          from v_df_workflow_admin;

        apex_json.write('is_super_admin', pkg_df_security.is_super_admin = 'Y');

        apex_json.open_object('kpis');
        apex_json.write('total', l_total);
        apex_json.write('current', l_current);
        apex_json.write('inactive', l_inactive);
        apex_json.write('types_covered', l_types);
        apex_json.close_object;

        apex_json.open_array('workflows');
        for w in (
            select *
              from v_df_workflow_admin
             order by case effective_status
                          when 'CURRENT'  then 1
                          when 'FUTURE'   then 2
                          when 'INACTIVE' then 3
                          else 4
                      end,
                      type_name,
                      scope_specificity desc,
                      priority_no,
                      version_no desc,
                      workflow_id
        ) loop
            write_workflow_row(w, p_include_rules => false);
        end loop;
        apex_json.close_array;
    end write_workflow_list_json;

    procedure write_workflow_detail_json(p_workflow_id in number) is
        l_rec v_df_workflow_admin%rowtype;
    begin
        select *
          into l_rec
          from v_df_workflow_admin
         where workflow_id = p_workflow_id;

        apex_json.open_object('workflow');
        write_workflow_fields(l_rec, p_include_rules => true);
        apex_json.close_object;
    exception
        when no_data_found then
            raise_application_error(-20222, 'Workflow not found: ' || p_workflow_id);
    end write_workflow_detail_json;

    -- -------------------------------------------------------------------------
    -- Page 109 Bootstrap JSON Provider (LOVs + Initial Data + Today ISO Date)
    -- -------------------------------------------------------------------------
    function get_page_bootstrap_json return clob is
        l_json_clob clob;
    begin
        apex_json.initialize_clob_output;
        apex_json.open_object;
        apex_json.write('today', to_char(trunc(sysdate), 'YYYY-MM-DD'));
        apex_json.write('steps_page_url', apex_page.get_url(p_page => 111));
        apex_json.write('policy_page_url', apex_page.get_url(p_page => 106));
        apex_json.write('preview_page_url', apex_page.get_url(p_page => 113));

        -- Workflows + KPIs
        write_workflow_list_json;

        -- Document Types LOV
        apex_json.open_array('doc_types');
        for dt in (
            select type_id, type_code, type_name, is_purchase_yn, active_yn
              from df_document_type
             where active_yn = 'Y'
                or type_id in (select type_id from df_workflow)
             order by type_name
        ) loop
            apex_json.open_object;
            apex_json.write('id', dt.type_id);
            apex_json.write('code', dt.type_code);
            apex_json.write('name', dt.type_name);
            apex_json.write('is_purchase_yn', dt.is_purchase_yn);
            apex_json.write('active_yn', dt.active_yn);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Organization LOVs (sourced from COMPANY, BRANCH_DEPO, and DEPARTMENTS)
        apex_json.open_array('companies');
        for c in (
            select company_id, company_code, display_label
              from v_df_company
             order by display_label, company_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    c.company_id);
            apex_json.write('code',  c.company_code);
            apex_json.write('label', c.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('units');
        for u in (
            select branch_depo_id, branch_code, display_label
              from v_df_branch_depo
             order by is_depo, display_label, branch_depo_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    u.branch_depo_id);
            apex_json.write('code',  u.branch_code);
            apex_json.write('label', u.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('locations');
        for l in (
            select branch_depo_id, branch_code, display_label
              from v_df_branch_depo
             order by is_depo, display_label, branch_depo_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    l.branch_depo_id);
            apex_json.write('code',  l.branch_code);
            apex_json.write('label', l.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('departments');
        for d in (
            select department_id, department_name, display_label
              from v_df_department
             order by display_label, department_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    d.department_id);
            apex_json.write('code',  d.department_name);
            apex_json.write('label', d.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.close_object;
        l_json_clob := replace(apex_json.get_clob_output, '</', '<\/');
        apex_json.free_output;
        return l_json_clob;
    end get_page_bootstrap_json;

    -- -------------------------------------------------------------------------
    -- Atomic Save (Create or Update DF_WORKFLOW)
    -- -------------------------------------------------------------------------
    procedure save_workflow_json(
        p_payload     in  clob,
        p_workflow_id out number
    ) is
        l_root        json_object_t;
        l_wf_id       number;
        l_code        varchar2(40);
        l_name        varchar2(150);
        l_type_id     number;
        l_company_id  number;
        l_company_cd  varchar2(30);
        l_unit_id     number;
        l_unit_cd     varchar2(30);
        l_location_id number;
        l_location_cd varchar2(30);
        l_dept_id     number;
        l_dept_cd     varchar2(200);
        l_version_no  number;
        l_eff_from    date;
        l_eff_to      date;
        l_priority_no number;
        l_active_yn   varchar2(1);
        l_app_user    varchar2(255) := coalesce(sys_context('APEX$SESSION', 'APP_USER'), user);
        l_old_wf      df_workflow%rowtype;
        l_doc_cnt     number := 0;
    begin
        savepoint sp_save_workflow;

        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20230, 'Empty request payload.');
        end if;

        l_root        := json_object_t.parse(p_payload);
        l_wf_id       := json_num(l_root, 'workflow_id', 'Workflow ID');
        l_code        := upper(json_str(l_root, 'workflow_code'));
        l_name        := json_str(l_root, 'workflow_name');
        l_type_id     := json_num(l_root, 'type_id', 'Document Type');
        l_company_id  := json_num(l_root, 'company_id', 'Company');
        l_company_cd  := json_str(l_root, 'company_code');
        l_unit_id     := json_num(l_root, 'unit_id', 'Unit');
        l_unit_cd     := json_str(l_root, 'unit_code');
        l_location_id := json_num(l_root, 'location_id', 'Location');
        l_location_cd := json_str(l_root, 'location_code');
        l_dept_id     := json_num(l_root, 'department_id', 'Department');
        l_dept_cd     := json_str(l_root, 'department_code');
        l_version_no  := nvl(json_num(l_root, 'version_no', 'Version No'), 1);
        l_eff_from    := nvl(json_date(l_root, 'effective_from', 'Effective From'), trunc(sysdate));
        l_eff_to      := json_date(l_root, 'effective_to', 'Effective To');
        l_priority_no := nvl(json_num(l_root, 'priority_no', 'Priority No'), 100);
        l_active_yn   := case when upper(nvl(json_str(l_root, 'active_yn'), 'N')) = 'Y' then 'Y' else 'N' end;

        -- Resolve canonical HR display codes when numeric IDs are provided
        if l_company_id is null then
            l_company_cd := null;
        elsif l_company_cd is null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30) into l_company_cd from company where id = l_company_id;
            exception when no_data_found then null;
            end;
        end if;

        if l_unit_id is null then
            l_unit_cd := null;
        elsif l_unit_cd is null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30) into l_unit_cd from branch_depo where id = l_unit_id;
            exception when no_data_found then null;
            end;
        end if;

        if l_location_id is null then
            l_location_cd := null;
        elsif l_location_cd is null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30) into l_location_cd from branch_depo where id = l_location_id;
            exception when no_data_found then null;
            end;
        end if;

        if l_dept_id is null then
            l_dept_cd := null;
        elsif l_dept_cd is null then
            begin
                select substr(trim(dept_name), 1, 200) into l_dept_cd from departments where id = l_dept_id;
            exception when no_data_found then null;
            end;
        end if;

        if l_code is null then
            raise_application_error(-20231, 'Workflow Code is required.');
        end if;
        if l_name is null then
            raise_application_error(-20232, 'Workflow Name is required.');
        end if;
        if l_type_id is null then
            raise_application_error(-20233, 'Document Type is required.');
        end if;

        if l_wf_id is null then
            insert into df_workflow (
                workflow_code, workflow_name, type_id,
                company_id, company_code,
                unit_id, unit_code,
                location_id, location_code,
                department_id, department_code,
                version_no, effective_from, effective_to,
                priority_no, active_yn, created_by
            ) values (
                l_code, l_name, l_type_id,
                l_company_id, l_company_cd,
                l_unit_id, l_unit_cd,
                l_location_id, l_location_cd,
                l_dept_id, l_dept_cd,
                l_version_no, l_eff_from, l_eff_to,
                l_priority_no, l_active_yn, l_app_user
            ) returning workflow_id into l_wf_id;
        else
            begin
                select * into l_old_wf from df_workflow where workflow_id = l_wf_id for update;
            exception
                when no_data_found then
                    raise_application_error(-20234, 'Workflow not found.');
            end;

            select count(*) into l_doc_cnt from df_document where workflow_id = l_wf_id;
            if l_doc_cnt > 0 then
                if upper(l_old_wf.workflow_code) <> l_code
                   or l_old_wf.type_id <> l_type_id
                   or l_old_wf.version_no <> l_version_no then
                    raise_application_error(-20235,
                        'Workflow Code, Document Type, and Version Number cannot be changed once documents have used this workflow. Create a New Version instead.');
                end if;
            end if;

            update df_workflow
               set workflow_code   = l_code,
                   workflow_name   = l_name,
                   type_id         = l_type_id,
                   company_id      = l_company_id,
                   company_code    = l_company_cd,
                   unit_id         = l_unit_id,
                   unit_code       = l_unit_cd,
                   location_id     = l_location_id,
                   location_code   = l_location_cd,
                   department_id   = l_dept_id,
                   department_code = l_dept_cd,
                   version_no      = l_version_no,
                   effective_from  = l_eff_from,
                   effective_to    = l_eff_to,
                   priority_no     = l_priority_no,
                   active_yn       = l_active_yn
             where workflow_id = l_wf_id;
        end if;

        validate_workflow(l_wf_id);
        p_workflow_id := l_wf_id;
    exception
        when dup_val_on_index then
            rollback to sp_save_workflow;
            raise_application_error(-20236,
                'A workflow with code "' || l_code || '" and version ' || l_version_no || ' already exists.');
        when others then
            rollback to sp_save_workflow;
            raise;
    end save_workflow_json;

    -- -------------------------------------------------------------------------
    -- Toggle Workflow Active Flag
    -- -------------------------------------------------------------------------
    procedure toggle_workflow_active(
        p_workflow_id in number,
        p_target_yn   in varchar2
    ) is
        l_target varchar2(1) := upper(trim(p_target_yn));
    begin
        savepoint sp_toggle_workflow;

        if p_workflow_id is null or l_target not in ('Y', 'N') then
            raise_application_error(-20240, 'Invalid workflow status parameters.');
        end if;

        update df_workflow
           set active_yn = l_target
         where workflow_id = p_workflow_id;

        if sql%rowcount = 0 then
            raise_application_error(-20241, 'Workflow not found.');
        end if;

        if l_target = 'Y' then
            validate_workflow(p_workflow_id);
        end if;
    exception
        when others then
            rollback to sp_toggle_workflow;
            raise;
    end toggle_workflow_active;

    -- -------------------------------------------------------------------------
    -- Copy Workflow as Next Version (Inactive Draft + Optional Steps/Conditions)
    -- -------------------------------------------------------------------------
    procedure create_new_version(
        p_source_workflow_id in  number,
        p_copy_steps_yn      in  varchar2 default 'Y',
        p_new_workflow_id    out number
    ) is
        l_src          df_workflow%rowtype;
        l_next_ver     number;
        l_new_step_id  number;
        l_copy_steps   varchar2(1) := case when upper(nvl(trim(p_copy_steps_yn), 'Y')) = 'Y' then 'Y' else 'N' end;
        l_app_user     varchar2(255) := coalesce(sys_context('APEX$SESSION', 'APP_USER'), user);
    begin
        savepoint sp_new_version;

        if p_source_workflow_id is null then
            raise_application_error(-20250, 'Source workflow ID is required.');
        end if;

        begin
            select *
              into l_src
              from df_workflow
             where workflow_id = p_source_workflow_id;
        exception
            when no_data_found then
                raise_application_error(-20251, 'Source workflow was not found.');
        end;

        select nvl(max(version_no), 0) + 1
          into l_next_ver
          from df_workflow
         where upper(workflow_code) = upper(l_src.workflow_code);

        insert into df_workflow (
            workflow_code, workflow_name, type_id,
            company_id, company_code,
            unit_id, unit_code,
            location_id, location_code,
            department_id, department_code,
            version_no, effective_from, effective_to,
            priority_no, active_yn, created_by
        ) values (
            l_src.workflow_code, l_src.workflow_name, l_src.type_id,
            l_src.company_id, l_src.company_code,
            l_src.unit_id, l_src.unit_code,
            l_src.location_id, l_src.location_code,
            l_src.department_id, l_src.department_code,
            l_next_ver, trunc(sysdate), null,
            l_src.priority_no, 'N', l_app_user
        ) returning workflow_id into p_new_workflow_id;

        if l_copy_steps = 'Y' then
            for s in (
                select *
                  from df_workflow_step
                 where workflow_id = p_source_workflow_id
                 order by step_no
            ) loop
                insert into df_workflow_step (
                    workflow_id, step_no, step_name, step_type,
                    actor_type, actor_id, actor_emp_id, action_required,
                    mandatory_yn, can_review_yn, can_return_yn,
                    can_reject_yn, active_yn, created_by
                ) values (
                    p_new_workflow_id, s.step_no, s.step_name, s.step_type,
                    s.actor_type, s.actor_id, s.actor_emp_id, s.action_required,
                    s.mandatory_yn, s.can_review_yn, s.can_return_yn,
                    s.can_reject_yn, s.active_yn, l_app_user
                ) returning step_id into l_new_step_id;

                insert into df_workflow_condition (
                    step_id, condition_no, field_name, operator_code,
                    value1, value2, active_yn
                )
                select l_new_step_id, c.condition_no, c.field_name, c.operator_code,
                       c.value1, c.value2, c.active_yn
                  from df_workflow_condition c
                 where c.step_id = s.step_id;
            end loop;
        end if;
    exception
        when others then
            rollback to sp_new_version;
            raise;
    end create_new_version;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Workflow (Only When No Documents/Rules/Routes Exist)
    -- -------------------------------------------------------------------------
    procedure delete_workflow(
        p_workflow_id in number,
        p_emp_id      in number default null
    ) is
        l_code      df_workflow.workflow_code%type;
        l_ver       df_workflow.version_no%type;
        l_doc_cnt   number;
        l_rule_cnt  number;
        l_route_cnt number;
        l_started   boolean := false;
    begin
        savepoint sp_delete_workflow;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete workflows');
        l_started := true;

        if p_workflow_id is null then
            raise_application_error(-20260, 'Workflow ID is required.');
        end if;

        begin
            select workflow_code, version_no
              into l_code, l_ver
              from df_workflow
             where workflow_id = p_workflow_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20241, 'Workflow not found.');
        end;

        select count(*) into l_doc_cnt from df_document where workflow_id = p_workflow_id;
        if l_doc_cnt > 0 then
            raise_application_error(-20261,
                'Cannot delete workflow "' || l_code || ' v' || l_ver || '" because ' || l_doc_cnt ||
                ' document transaction(s) reference it. Deactivate it instead.');
        end if;

        select count(*)
          into l_route_cnt
          from df_document_route dr
          join df_workflow_step s on s.step_id = dr.source_id
         where dr.source_type = 'WORKFLOW_STEP'
           and s.workflow_id = p_workflow_id;
        if l_route_cnt > 0 then
            raise_application_error(-20262,
                'Cannot delete workflow "' || l_code || ' v' || l_ver || '" because ' || l_route_cnt ||
                ' document route transaction(s) reference its steps. Deactivate it instead.');
        end if;

        select count(*) into l_rule_cnt from df_approval_rule where workflow_id = p_workflow_id;
        if l_rule_cnt > 0 then
            raise_application_error(-20263,
                'Cannot delete workflow "' || l_code || ' v' || l_ver || '" because ' || l_rule_cnt ||
                ' approval policy rule(s) are linked to it. Delete unused policies first.');
        end if;

        delete from df_workflow_condition
         where step_id in (select step_id from df_workflow_step where workflow_id = p_workflow_id);
        delete from df_workflow_step where workflow_id = p_workflow_id;
        delete from df_workflow where workflow_id = p_workflow_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_delete_workflow;
            raise;
    end delete_workflow;

end pkg_df_workflow_api;
/

-- =============================================================================
-- BEGIN: 16_workflow_steps_preview_api.sql
-- =============================================================================
-- =============================================================================
-- Workflow Steps, Conditions and Route Preview API (Oracle 19c / APEX 21.2)
-- Objects created:
--   1. V_DF_WORKFLOW_STEP_ADMIN  (admin view of DF_WORKFLOW_STEP + condition counts)
--   2. PKG_DF_STEP_PREVIEW_API   (pure DB validation, JSON providers, atomic DML,
--                                 and rollback-safe live route simulation)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - Page 111 UI lives in apex_page_111_workflow_steps/
--   - Page 113 UI lives in apex_page_113_route_preview/
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace view v_df_workflow_step_admin as
select s.step_id,
       s.workflow_id,
       w.workflow_code,
       w.workflow_name,
       w.version_no,
       w.type_id,
       dt.type_code,
       dt.type_name,
       dt.is_purchase_yn,
       s.step_no,
       s.step_name,
       s.step_type,
       s.actor_type,
       s.actor_id,
       s.actor_emp_id,
       s.action_required,
       s.mandatory_yn,
       s.can_review_yn,
       s.can_return_yn,
       s.can_reject_yn,
       s.active_yn,
       (select count(*)
          from df_workflow_condition c
         where c.step_id = s.step_id
           and c.active_yn = 'Y') active_condition_count,
       (select count(*)
          from df_workflow_condition c
         where c.step_id = s.step_id) total_condition_count,
       (select count(*)
          from df_document_route dr
         where dr.source_type = 'WORKFLOW_STEP'
           and dr.source_id = s.step_id) route_usage_count,
       case
           when exists (
               select 1
                 from df_document_route dr
                where dr.source_type = 'WORKFLOW_STEP'
                  and dr.source_id = s.step_id
           ) then 'N'
           else 'Y'
       end can_delete_yn,
       s.created_by,
       s.created_at
  from df_workflow_step s
  join df_workflow w on w.workflow_id = s.workflow_id
  join df_document_type dt on dt.type_id = w.type_id;

create or replace package pkg_df_step_preview_api authid definer as
    -- Display formatting helper
    function fmt_actor_label(p_actor_type in varchar2, p_actor_id in varchar2) return varchar2;

    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN
    procedure emit_clob(p_clob in clob);

    -- Shared active employee autocomplete JSON writer
    procedure write_employee_search_json(p_term in varchar2);

    -- Page 111 (Workflow Steps and Conditions Studio)
    function get_p111_bootstrap_json(p_workflow_id in number default null) return clob;
    procedure write_workflow_steps_json(p_workflow_id in number);
    procedure save_workflow_steps_json(
        p_payload     in  clob,
        p_workflow_id out number
    );

    procedure delete_workflow_step(
        p_step_id in number,
        p_emp_id  in number default null
    );

    -- Page 113 (Route Preview and Live Simulator)
    function get_p113_bootstrap_json return clob;
    procedure simulate_route_json(p_payload in clob);
end pkg_df_step_preview_api;
/

create or replace package body pkg_df_step_preview_api as

    -- -------------------------------------------------------------------------
    -- Internal JSON parsing helpers
    -- -------------------------------------------------------------------------
    function json_str(p_obj in json_object_t, p_key in varchar2) return varchar2 is
        l_elem json_element_t;
    begin
        if not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_string then
            return trim(p_obj.get_string(p_key));
        elsif l_elem.is_number then
            return to_char(p_obj.get_number(p_key));
        elsif l_elem.is_boolean then
            return case when p_obj.get_boolean(p_key) then 'Y' else 'N' end;
        end if;
        return null;
    end json_str;

    function json_num(
        p_obj        in json_object_t,
        p_key        in varchar2,
        p_field_name in varchar2
    ) return number is
        l_elem json_element_t;
        l_raw  varchar2(200);
    begin
        if not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_number then
            return p_obj.get_number(p_key);
        end if;
        l_raw := trim(replace(p_obj.get_string(p_key), ',', ''));
        if l_raw is null then
            return null;
        end if;
        return to_number(l_raw, '999999999999999999999999D9999999999', 'NLS_NUMERIC_CHARACTERS=''.,''');
    exception
        when value_error then
            begin
                return to_number(l_raw);
            exception
                when value_error then
                    raise_application_error(-20301, p_field_name || ' must be a valid number.');
            end;
    end json_num;

    function fmt_actor_label(p_actor_type in varchar2, p_actor_id in varchar2) return varchar2 is
        l_label varchar2(300);
        l_raw   varchar2(60) := trim(p_actor_id);
    begin
        case upper(nvl(p_actor_type, ''))
            when 'EMPLOYEE' then
                begin
                    if regexp_like(l_raw, '^\d+$') then
                        select trim(e.f_name || ' ' || e.l_name) ||
                               case when e.emp_id is not null then ' (' || upper(e.emp_id) || ')' end
                          into l_label
                          from employees e
                         where e.id = to_number(l_raw);
                    else
                        select lbl into l_label
                          from (
                                select trim(e.f_name || ' ' || e.l_name) || ' (' || upper(e.emp_id) || ')' lbl
                                  from employees e
                                 where upper(e.emp_id) = upper(l_raw)
                                 order by case when nvl(e.status, 0) = 1 then 0 else 1 end,
                                          e.upd_date desc nulls last, e.id desc
                               )
                         where rownum = 1;
                    end if;
                exception
                    when no_data_found then
                        l_label := nvl(l_raw, 'Unassigned Employee');
                end;
            when 'ROLE' then
                begin
                    select role_name || ' (' || role_code || ')'
                      into l_label
                      from df_role
                     where role_code = upper(p_actor_id)
                       and rownum = 1;
                exception
                    when no_data_found then
                        l_label := nvl(p_actor_id, 'Unassigned Role');
                end;
            when 'DEPT_HEAD'        then l_label := 'Applicant Department Head';
            when 'ITEM_EXPERT'      then l_label := 'Item Expert';
            when 'CONCERNED_ED'     then l_label := 'Concerned ED';
            when 'DOCUMENT_CREATOR' then l_label := 'Document Creator';
            else l_label := initcap(replace(p_actor_type, '_', ' '));
        end case;
        return l_label;
    end fmt_actor_label;

    procedure emit_clob(p_clob in clob) is
        l_len    pls_integer := nvl(dbms_lob.getlength(p_clob), 0);
        l_offset pls_integer := 1;
        l_chunk  pls_integer := 8000;
    begin
        while l_offset <= l_len loop
            sys.htp.prn(dbms_lob.substr(p_clob, l_chunk, l_offset));
            l_offset := l_offset + l_chunk;
        end loop;
    end emit_clob;

    -- -------------------------------------------------------------------------
    -- Shared Active Employee Search JSON (queries EMPLOYEES directly; no full window sort)
    -- -------------------------------------------------------------------------
    procedure write_employee_search_json(p_term in varchar2) is
        l_term varchar2(200) := upper(trim(p_term));
    begin
        apex_json.open_array('items');
        if l_term is null then
            for r in (
                select e.id employee_id,
                       upper(e.emp_id) employee_code,
                       trim(e.f_name || ' ' || e.l_name) employee_name,
                       trim(des.designation) designation_name,
                       trim(dep.dept_name) department_name,
                       e.email, e.com_id company_id, e.branch_id unit_id,
                       e.loc_id location_id, e.dept_id department_id
                  from employees e
                  left join designations des on des.id = e.desig_id
                  left join departments dep on dep.id = e.dept_id
                 where nvl(e.status, 0) = 1
                   and rownum <= 25
            ) loop
                apex_json.open_object;
                apex_json.write('id',               r.employee_id);
                apex_json.write('code',             nvl(r.employee_code, to_char(r.employee_id)));
                apex_json.write('name',             r.employee_name);
                apex_json.write('designation_name', r.designation_name);
                apex_json.write('department_name',  r.department_name);
                apex_json.write('label',            r.employee_name || ' (' || nvl(r.employee_code, to_char(r.employee_id)) || ')' ||
                                                    case when r.designation_name is not null
                                                         then ' - ' || r.designation_name end);
                apex_json.write('email',            r.email);
                apex_json.write('company_id',       r.company_id);
                apex_json.write('unit_id',          r.unit_id);
                apex_json.write('location_id',      r.location_id);
                apex_json.write('department_id',    r.department_id);
                apex_json.close_object;
            end loop;
        else
            for r in (
                select e.id employee_id,
                       upper(e.emp_id) employee_code,
                       trim(e.f_name || ' ' || e.l_name) employee_name,
                       trim(des.designation) designation_name,
                       trim(dep.dept_name) department_name,
                       e.email, e.com_id company_id, e.branch_id unit_id,
                       e.loc_id location_id, e.dept_id department_id
                  from employees e
                  left join designations des on des.id = e.desig_id
                  left join departments dep on dep.id = e.dept_id
                 where nvl(e.status, 0) = 1
                   and (to_char(e.id) = l_term
                        or upper(e.emp_id) like '%' || l_term || '%'
                        or upper(e.f_name || ' ' || e.l_name) like '%' || l_term || '%'
                        or upper(nvl(des.designation, '')) like '%' || l_term || '%'
                        or upper(nvl(dep.dept_name, '')) like '%' || l_term || '%'
                        or upper(nvl(e.email, '')) like '%' || l_term || '%')
                 order by case when upper(e.emp_id) = l_term or to_char(e.id) = l_term then 0
                               when upper(e.emp_id) like l_term || '%' then 1
                               else 2 end,
                          e.f_name, e.l_name, e.id
                 fetch first 25 rows only
            ) loop
                apex_json.open_object;
                apex_json.write('id',               r.employee_id);
                apex_json.write('code',             nvl(r.employee_code, to_char(r.employee_id)));
                apex_json.write('name',             r.employee_name);
                apex_json.write('designation_name', r.designation_name);
                apex_json.write('department_name',  r.department_name);
                apex_json.write('label',            r.employee_name || ' (' || nvl(r.employee_code, to_char(r.employee_id)) || ')' ||
                                                    case when r.designation_name is not null
                                                         then ' - ' || r.designation_name end);
                apex_json.write('email',            r.email);
                apex_json.write('company_id',       r.company_id);
                apex_json.write('unit_id',          r.unit_id);
                apex_json.write('location_id',      r.location_id);
                apex_json.write('department_id',    r.department_id);
                apex_json.close_object;
            end loop;
        end if;
        apex_json.close_array;
    end write_employee_search_json;

    -- -------------------------------------------------------------------------
    -- Internal: writes selected workflow metadata + steps + conditions + linked rules
    -- -------------------------------------------------------------------------
    procedure write_workflow_steps_payload(p_workflow_id in number) is
        l_wf v_df_workflow_admin%rowtype;
    begin
        apex_json.write('is_super_admin', pkg_df_security.is_super_admin = 'Y');

        if p_workflow_id is null then
            apex_json.write('workflow', cast(null as varchar2));
            apex_json.open_array('steps');
            apex_json.close_array;
            apex_json.open_array('linked_rules');
            apex_json.close_array;
            apex_json.open_array('reserved_rule_steps');
            apex_json.close_array;
            return;
        end if;

        begin
            select * into l_wf
              from v_df_workflow_admin
             where workflow_id = p_workflow_id;
        exception
            when no_data_found then
                raise_application_error(-20302, 'Workflow not found: ' || p_workflow_id);
        end;

        apex_json.open_object('workflow');
        apex_json.write('workflow_id',       l_wf.workflow_id);
        apex_json.write('workflow_code',     l_wf.workflow_code);
        apex_json.write('workflow_name',     l_wf.workflow_name);
        apex_json.write('type_id',           l_wf.type_id);
        apex_json.write('type_code',         l_wf.type_code);
        apex_json.write('type_name',         l_wf.type_name);
        apex_json.write('is_purchase_yn',    l_wf.is_purchase_yn);
        apex_json.write('company_id',        l_wf.company_id);
        apex_json.write('company_code',      l_wf.company_code);
        apex_json.write('unit_id',           l_wf.unit_id);
        apex_json.write('unit_code',         l_wf.unit_code);
        apex_json.write('location_id',       l_wf.location_id);
        apex_json.write('location_code',     l_wf.location_code);
        apex_json.write('department_id',     l_wf.department_id);
        apex_json.write('department_code',   l_wf.department_code);
        apex_json.write('version_no',        l_wf.version_no);
        apex_json.write('priority_no',       l_wf.priority_no);
        apex_json.write('active_yn',         l_wf.active_yn);
        apex_json.write('effective_status',  l_wf.effective_status);
        apex_json.write('scope_specificity', l_wf.scope_specificity);
        apex_json.write('scope_summary',     l_wf.scope_summary);
        apex_json.write('document_count',    l_wf.document_count);
        apex_json.close_object;

        -- Steps with nested conditions
        apex_json.open_array('steps');
        for s in (
            select step_id, step_no, step_name, step_type, actor_type, actor_id, actor_emp_id,
                   action_required, mandatory_yn, can_review_yn, can_return_yn,
                   can_reject_yn, active_yn,
                   (select count(*)
                      from df_document_route dr
                     where dr.source_type = 'WORKFLOW_STEP'
                       and dr.source_id = ws.step_id) tx_usage_count
              from df_workflow_step ws
             where workflow_id = p_workflow_id
             order by step_no, step_id
        ) loop
            declare
                l_eff_actor varchar2(60) := case when s.actor_type = 'EMPLOYEE'
                    then coalesce(to_char(s.actor_emp_id), s.actor_id)
                    else s.actor_id end;
            begin
                apex_json.open_object;
                apex_json.write('step_id',         s.step_id);
                apex_json.write('step_no',         s.step_no);
                apex_json.write('step_name',       s.step_name);
                apex_json.write('step_type',       s.step_type);
                apex_json.write('actor_type',      s.actor_type);
                apex_json.write('actor_id',        l_eff_actor);
                apex_json.write('actor_emp_id',    s.actor_emp_id);
                apex_json.write('actor_label',     fmt_actor_label(s.actor_type, l_eff_actor));
                apex_json.write('action_required', s.action_required);
                apex_json.write('mandatory_yn',    s.mandatory_yn);
                apex_json.write('can_review_yn',   s.can_review_yn);
                apex_json.write('can_return_yn',   s.can_return_yn);
                apex_json.write('can_reject_yn',   s.can_reject_yn);
                apex_json.write('active_yn',       s.active_yn);
                apex_json.write('tx_usage_count',  s.tx_usage_count);
                apex_json.write('can_delete_yn',   case when s.tx_usage_count = 0 then 'Y' else 'N' end);

                apex_json.open_array('conditions');
                for c in (
                    select condition_id, condition_no, field_name, operator_code,
                           value1, value2, active_yn
                      from df_workflow_condition
                     where step_id = s.step_id
                     order by condition_no, condition_id
                ) loop
                    apex_json.open_object;
                    apex_json.write('condition_id',  c.condition_id);
                    apex_json.write('condition_no',  c.condition_no);
                    apex_json.write('field_name',    c.field_name);
                    apex_json.write('operator_code', c.operator_code);
                    apex_json.write('value1',        c.value1);
                    apex_json.write('value2',        c.value2);
                    apex_json.write('active_yn',     c.active_yn);
                    apex_json.close_object;
                end loop;
                apex_json.close_array;

                apex_json.close_object;
            end;
        end loop;
        apex_json.close_array;

        -- Linked approval policies (read-only context + step collision awareness)
        apex_json.open_array('linked_rules');
        for r in (
            select rule_id, rule_name, effective_status, scope_summary,
                   active_step_count, min_amount, max_amount
              from v_df_approval_rule_admin
             where workflow_id = p_workflow_id
             order by active_yn desc, scope_specificity desc, priority_no, rule_id
        ) loop
            apex_json.open_object;
            apex_json.write('rule_id',           r.rule_id);
            apex_json.write('rule_name',         r.rule_name);
            apex_json.write('effective_status',  r.effective_status);
            apex_json.write('scope_summary',     r.scope_summary);
            apex_json.write('active_step_count', r.active_step_count);
            apex_json.write('edit_url',
                apex_page.get_url(p_page => 108, p_items => 'P108_RULE_ID',
                                  p_values => to_char(r.rule_id)));
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Reserved active approval rule step numbers on this workflow
        apex_json.open_array('reserved_rule_steps');
        for rs in (
            select distinct s.step_no, s.step_name, r.rule_name
              from df_approval_rule_step s
              join df_approval_rule r on r.rule_id = s.rule_id
             where r.workflow_id = p_workflow_id
               and r.active_yn = 'Y'
               and s.active_yn = 'Y'
             order by s.step_no
        ) loop
            apex_json.open_object;
            apex_json.write('step_no',   rs.step_no);
            apex_json.write('step_name', rs.step_name);
            apex_json.write('rule_name', rs.rule_name);
            apex_json.close_object;
        end loop;
        apex_json.close_array;
    end write_workflow_steps_payload;

    procedure write_workflow_steps_json(p_workflow_id in number) is
    begin
        write_workflow_steps_payload(p_workflow_id);
    end write_workflow_steps_json;

    -- -------------------------------------------------------------------------
    -- Page 111 Bootstrap JSON
    -- -------------------------------------------------------------------------
    function get_p111_bootstrap_json(p_workflow_id in number default null) return clob is
        l_selected_wf number := p_workflow_id;
        l_json_clob   clob;
    begin
        if l_selected_wf is null then
            begin
                select workflow_id into l_selected_wf
                  from (
                        select workflow_id
                          from v_df_workflow_admin
                         order by case effective_status
                                    when 'CURRENT'  then 1
                                    when 'FUTURE'   then 2
                                    when 'INACTIVE' then 3
                                    else 4
                                  end,
                                  type_name, workflow_name, version_no desc
                       )
                 where rownum = 1;
            exception
                when no_data_found then
                    l_selected_wf := null;
            end;
        end if;

        apex_json.initialize_clob_output;
        apex_json.open_object;

        apex_json.write('page109_url', apex_page.get_url(p_page => 109));
        apex_json.write('page106_url', apex_page.get_url(p_page => 106));
        apex_json.write('page113_url', apex_page.get_url(p_page => 113));

        -- All workflows for selector
        apex_json.open_array('workflows');
        for w in (
            select workflow_id, workflow_code, workflow_name, version_no,
                   type_id, type_code, type_name, is_purchase_yn,
                   scope_summary, effective_status, active_step_count, active_rule_count
              from v_df_workflow_admin
             order by case effective_status
                        when 'CURRENT'  then 1
                        when 'FUTURE'   then 2
                        when 'INACTIVE' then 3
                        else 4
                      end,
                      type_name, workflow_name, version_no desc
        ) loop
            apex_json.open_object;
            apex_json.write('id',                w.workflow_id);
            apex_json.write('code',              w.workflow_code);
            apex_json.write('name',              w.workflow_name);
            apex_json.write('version_no',        w.version_no);
            apex_json.write('type_id',           w.type_id);
            apex_json.write('type_code',         w.type_code);
            apex_json.write('type_name',         w.type_name);
            apex_json.write('is_purchase_yn',    w.is_purchase_yn);
            apex_json.write('scope_summary',     w.scope_summary);
            apex_json.write('effective_status',  w.effective_status);
            apex_json.write('active_step_count', w.active_step_count);
            apex_json.write('active_rule_count', w.active_rule_count);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Active roles LOV
        apex_json.open_array('roles');
        for r in (
            select role_code, role_name
              from df_role
             where active_yn = 'Y'
             order by role_name
        ) loop
            apex_json.open_object;
            apex_json.write('code',  r.role_code);
            apex_json.write('name',  r.role_name);
            apex_json.write('label', r.role_name || ' (' || r.role_code || ')');
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Currently selected workflow detail
        write_workflow_steps_payload(l_selected_wf);

        apex_json.close_object;
        l_json_clob := apex_json.get_clob_output;
        apex_json.free_output;
        return l_json_clob;
    end get_p111_bootstrap_json;

    -- -------------------------------------------------------------------------
    -- Page 111 Atomic Save: Steps + Nested Conditions for one Workflow
    -- -------------------------------------------------------------------------
    procedure save_workflow_steps_json(
        p_payload     in  clob,
        p_workflow_id out number
    ) is
        l_root         json_object_t;
        l_steps_arr    json_array_t;
        l_conds_arr    json_array_t;
        l_st           json_object_t;
        l_cd           json_object_t;

        l_wf_id        number;
        l_wf_exists    number;
        l_step_id      number;
        l_step_no      number;
        l_step_name    varchar2(150);
        l_step_type    varchar2(20);
        l_actor_type   varchar2(30);
        l_actor_id     varchar2(60);
        l_actor_emp_id number;
        l_action_req   varchar2(20);
        l_mandatory    varchar2(1);
        l_can_rev      varchar2(1);
        l_can_ret      varchar2(1);
        l_can_rej      varchar2(1);
        l_active_yn    varchar2(1);

        l_cond_id      number;
        l_cond_no      number;
        l_field_name   varchar2(30);
        l_op_code      varchar2(10);
        l_val1         varchar2(4000);
        l_val2         varchar2(4000);
        l_cond_active  varchar2(1);
        l_num_check    number;
        l_valid_cnt    number;
        l_tx_cnt       number;
        l_collision    varchar2(400);

        type t_num_set is table of boolean index by pls_integer;
        l_seen_nos     t_num_set;
        l_kept_ids     t_num_set;
        l_kept_cids    t_num_set;
        l_kept_count   pls_integer := 0;
    begin
        savepoint sp_save_wf_steps;

        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20310, 'Empty workflow steps payload.');
        end if;

        l_root  := json_object_t.parse(p_payload);
        l_wf_id := json_num(l_root, 'workflow_id', 'Workflow');
        if l_wf_id is null then
            raise_application_error(-20311, 'Workflow is required.');
        end if;

        select count(*) into l_wf_exists from df_workflow where workflow_id = l_wf_id;
        if l_wf_exists = 0 then
            raise_application_error(-20312, 'Selected workflow does not exist.');
        end if;

        -- Lock parent workflow row during atomic update
        select workflow_id into l_wf_id from df_workflow where workflow_id = l_wf_id for update;

        -- Offset existing step numbers temporarily to allow seamless reordering
        update df_workflow_step
           set step_no = step_no + 10000000
         where workflow_id = l_wf_id;

        if l_root.has('steps') and not l_root.get('steps').is_null then
            l_steps_arr := l_root.get_array('steps');

            for i in 0 .. l_steps_arr.get_size - 1 loop
                l_st         := treat(l_steps_arr.get(i) as json_object_t);
                l_step_id    := json_num(l_st, 'step_id', 'Step ID');
                l_step_no    := json_num(l_st, 'step_no', 'Step Number (row ' || (i + 1) || ')');
                l_step_name  := substr(json_str(l_st, 'step_name'), 1, 150);
                l_step_type  := upper(nvl(json_str(l_st, 'step_type'), 'RECOMMEND'));
                l_actor_type := upper(json_str(l_st, 'actor_type'));
                l_actor_id   := upper(json_str(l_st, 'actor_id'));
                l_action_req := upper(nvl(json_str(l_st, 'action_required'), 'FORWARD'));
                l_mandatory  := case when upper(nvl(json_str(l_st, 'mandatory_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;
                l_can_rev    := case when upper(nvl(json_str(l_st, 'can_review_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;
                l_can_ret    := case when upper(nvl(json_str(l_st, 'can_return_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;
                l_can_rej    := case when upper(nvl(json_str(l_st, 'can_reject_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;
                l_active_yn  := case when upper(nvl(json_str(l_st, 'active_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;

                if l_step_no is null or l_step_no <= 0 or l_step_no <> trunc(l_step_no) then
                    raise_application_error(-20313, 'Row ' || (i + 1) || ': Step Number must be a positive whole number.');
                end if;
                if l_seen_nos.exists(l_step_no) then
                    raise_application_error(-20314, 'Duplicate Step Number ' || l_step_no || ' in workflow steps.');
                end if;
                l_seen_nos(l_step_no) := true;

                if l_step_name is null then
                    raise_application_error(-20315, 'Step ' || l_step_no || ': Step Name is required.');
                end if;
                if l_step_type not in ('REVIEW','RECOMMEND','CHECK','APPROVAL','FINAL_APPROVAL') then
                    raise_application_error(-20316, 'Step ' || l_step_no || ': Invalid Step Type.');
                end if;
                if l_actor_type not in ('EMPLOYEE','ROLE','DEPT_HEAD','ITEM_EXPERT','CONCERNED_ED','DOCUMENT_CREATOR') then
                    raise_application_error(-20317, 'Step ' || l_step_no || ': Invalid Actor Type.');
                end if;
                if l_action_req not in ('FORWARD','RECOMMEND','APPROVE') then
                    raise_application_error(-20318, 'Step ' || l_step_no || ': Action Required must be FORWARD, RECOMMEND, or APPROVE.');
                end if;

                l_actor_emp_id := null;
                if l_actor_type in ('EMPLOYEE', 'ROLE') then
                    if l_actor_type = 'ROLE' then
                        if l_actor_id is null then
                            raise_application_error(-20319, 'Step ' || l_step_no || ': ROLE requires selecting an Actor.');
                        end if;
                        select count(*) into l_valid_cnt from df_role where upper(role_code) = l_actor_id;
                        if l_valid_cnt = 0 then
                            raise_application_error(-20320, 'Step ' || l_step_no || ': Role "' || l_actor_id || '" does not exist.');
                        end if;
                    else
                        l_actor_emp_id := json_num(l_st, 'actor_emp_id', 'Step ' || l_step_no || ' Employee ID');
                        if l_actor_emp_id is null and l_actor_id is not null then
                            if regexp_like(l_actor_id, '^\d+$') then
                                l_actor_emp_id := to_number(l_actor_id);
                            else
                                begin
                                    select e.id into l_actor_emp_id
                                      from employees e
                                     where upper(e.emp_id) = upper(l_actor_id)
                                       and nvl(e.status, 0) = 1
                                       and rownum = 1;
                                exception
                                    when no_data_found then
                                        l_actor_emp_id := null;
                                end;
                            end if;
                        end if;
                        if l_actor_emp_id is null then
                            raise_application_error(-20319, 'Step ' || l_step_no || ': EMPLOYEE requires selecting an active Employee.');
                        end if;
                        select count(*) into l_valid_cnt
                          from employees
                         where id = l_actor_emp_id
                           and nvl(status, 0) = 1;
                        if l_valid_cnt = 0 then
                            raise_application_error(-20321, 'Step ' || l_step_no || ': Employee ID "' || l_actor_emp_id || '" is not active.');
                        end if;
                        l_actor_id := to_char(l_actor_emp_id);
                    end if;
                else
                    l_actor_id := null;
                    l_actor_emp_id := null;
                end if;

                if l_step_id is not null then
                    update df_workflow_step
                       set step_no         = l_step_no,
                           step_name       = l_step_name,
                           step_type       = l_step_type,
                           actor_type      = l_actor_type,
                           actor_id        = l_actor_id,
                           actor_emp_id    = l_actor_emp_id,
                           action_required = l_action_req,
                           mandatory_yn    = l_mandatory,
                           can_review_yn   = l_can_rev,
                           can_return_yn   = l_can_ret,
                           can_reject_yn   = l_can_rej,
                           active_yn       = l_active_yn
                     where step_id     = l_step_id
                       and workflow_id = l_wf_id;

                    if sql%rowcount = 0 then
                        l_step_id := null;
                    end if;
                end if;

                if l_step_id is null then
                    insert into df_workflow_step(
                        workflow_id, step_no, step_name, step_type, actor_type, actor_id, actor_emp_id,
                        action_required, mandatory_yn, can_review_yn, can_return_yn,
                        can_reject_yn, active_yn)
                    values (
                        l_wf_id, l_step_no, l_step_name, l_step_type, l_actor_type, l_actor_id, l_actor_emp_id,
                        l_action_req, l_mandatory, l_can_rev, l_can_ret,
                        l_can_rej, l_active_yn)
                    returning step_id into l_step_id;
                end if;

                l_kept_ids(l_step_id) := true;
                l_kept_count := l_kept_count + 1;

                -- Upsert step conditions cleanly (preserve existing IDs; Super Admin only for deleting saved conditions)
                l_kept_cids.delete;
                update df_workflow_condition
                   set condition_no = condition_no + 10000000
                 where step_id = l_step_id;

                if l_st.has('conditions') and not l_st.get('conditions').is_null then
                    l_conds_arr := l_st.get_array('conditions');
                    for j in 0 .. l_conds_arr.get_size - 1 loop
                        l_cd          := treat(l_conds_arr.get(j) as json_object_t);
                        l_cond_id     := json_num(l_cd, 'condition_id', 'Condition ID');
                        l_cond_no     := (j + 1) * 10;
                        l_field_name  := upper(json_str(l_cd, 'field_name'));
                        l_op_code     := upper(json_str(l_cd, 'operator_code'));
                        l_val1        := json_str(l_cd, 'value1');
                        l_val2        := json_str(l_cd, 'value2');
                        l_cond_active := case when upper(nvl(json_str(l_cd, 'active_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;

                        if l_field_name not in (
                            'TYPE_ID','COMPANY_ID','UNIT_ID','LOCATION_ID','DEPARTMENT_ID',
                            'COMPANY_CODE','UNIT_CODE','LOCATION_CODE','DEPARTMENT_CODE',
                            'TOTAL_AMOUNT','ITEM_ID') then
                            raise_application_error(-20322,
                                'Step ' || l_step_no || ' Condition #' || (j + 1) || ': Unsupported field "' || l_field_name || '".');
                        end if;
                        if l_op_code not in ('=','<>','>','>=','<','<=','BETWEEN','IN') then
                            raise_application_error(-20323,
                                'Step ' || l_step_no || ' Condition #' || (j + 1) || ': Unsupported operator "' || l_op_code || '".');
                        end if;
                        if l_val1 is null then
                            raise_application_error(-20324,
                                'Step ' || l_step_no || ' Condition #' || (j + 1) || ': Value 1 is required.');
                        end if;
                        if l_op_code = 'BETWEEN' and l_val2 is null then
                            raise_application_error(-20325,
                                'Step ' || l_step_no || ' Condition #' || (j + 1) || ': BETWEEN requires Value 2.');
                        end if;
                        if l_op_code <> 'BETWEEN' then
                            l_val2 := null;
                        end if;

                        -- Validate numeric fields when not using IN
                        if l_field_name in ('TYPE_ID','COMPANY_ID','UNIT_ID','LOCATION_ID','DEPARTMENT_ID','TOTAL_AMOUNT','ITEM_ID')
                           and l_op_code <> 'IN' then
                            begin
                                l_num_check := to_number(replace(l_val1, ',', ''));
                                if l_op_code = 'BETWEEN' then
                                    l_num_check := to_number(replace(l_val2, ',', ''));
                                end if;
                            exception
                                when value_error then
                                    raise_application_error(-20326,
                                        'Step ' || l_step_no || ' Condition #' || (j + 1) ||
                                        ': Numeric value required for ' || l_field_name || '.');
                            end;
                        end if;

                        if l_cond_id is not null then
                            update df_workflow_condition
                               set condition_no  = l_cond_no,
                                   field_name    = l_field_name,
                                   operator_code = l_op_code,
                                   value1        = l_val1,
                                   value2        = l_val2,
                                   active_yn     = l_cond_active
                             where condition_id = l_cond_id
                               and step_id      = l_step_id;
                            if sql%rowcount = 0 then
                                l_cond_id := null;
                            end if;
                        end if;

                        if l_cond_id is null then
                            insert into df_workflow_condition(
                                step_id, condition_no, field_name, operator_code,
                                value1, value2, active_yn)
                            values (
                                l_step_id, l_cond_no, l_field_name, l_op_code,
                                l_val1, l_val2, l_cond_active)
                            returning condition_id into l_cond_id;
                        end if;

                        l_kept_cids(l_cond_id) := true;
                    end loop;
                end if;

                for rem_c in (
                    select condition_id
                      from df_workflow_condition
                     where step_id = l_step_id
                ) loop
                    if not l_kept_cids.exists(rem_c.condition_id) then
                        pkg_df_security.assert_super_admin(p_action => 'delete saved workflow step conditions');
                        select count(*)
                          into l_tx_cnt
                          from df_document_route dr
                         where dr.source_type = 'WORKFLOW_STEP'
                           and dr.source_id = l_step_id;
                        if l_tx_cnt > 0 then
                            raise_application_error(-20328,
                                'Cannot delete condition on step "' || l_step_name || '" because ' || l_tx_cnt ||
                                ' document route transaction(s) reference this step. Uncheck On (Active) instead.');
                        end if;
                        delete from df_workflow_condition where condition_id = rem_c.condition_id;
                    end if;
                end loop;
            end loop;
        end if;

        -- Delete steps removed by the user (Super Admin only, and only if no route transactions exist)
        for rem in (
            select step_id, step_name
              from df_workflow_step
             where workflow_id = l_wf_id
        ) loop
            if not l_kept_ids.exists(rem.step_id) then
                pkg_df_security.assert_super_admin(p_action => 'delete saved workflow steps');
                select count(*)
                  into l_tx_cnt
                  from df_document_route dr
                 where dr.source_type = 'WORKFLOW_STEP'
                   and dr.source_id = rem.step_id;
                if l_tx_cnt > 0 then
                    raise_application_error(-20329,
                        'Cannot delete workflow step "' || rem.step_name || '" because ' || l_tx_cnt ||
                        ' document route transaction(s) reference it. Uncheck Active instead.');
                end if;
                delete from df_workflow_condition where step_id = rem.step_id;
                delete from df_workflow_step where step_id = rem.step_id;
            end if;
        end loop;

        -- Validate no step number collisions with active linked approval rule steps
        select listagg(to_char(ws.step_no), ', ') within group (order by ws.step_no)
          into l_collision
          from df_workflow_step ws
          join df_approval_rule r on r.workflow_id = ws.workflow_id and r.active_yn = 'Y'
          join df_approval_rule_step rs on rs.rule_id = r.rule_id and rs.active_yn = 'Y'
                                        and rs.step_no = ws.step_no
         where ws.workflow_id = l_wf_id
           and ws.active_yn = 'Y';

        if l_collision is not null then
            raise_application_error(-20327,
                'Step number(s) ' || l_collision ||
                ' conflict with active Approval Policy ladder steps. Use lower numbers (e.g. 10, 20, 30) for workflow steps.');
        end if;

        p_workflow_id := l_wf_id;
    exception
        when others then
            rollback to sp_save_wf_steps;
            raise;
    end save_workflow_steps_json;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Single Workflow Step (Only When No Route Transactions Exist)
    -- -------------------------------------------------------------------------
    procedure delete_workflow_step(
        p_step_id in number,
        p_emp_id  in number default null
    ) is
        l_step_name df_workflow_step.step_name%type;
        l_tx_cnt    number;
        l_started   boolean := false;
    begin
        savepoint sp_del_wf_step;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete workflow steps');
        l_started := true;

        begin
            select step_name
              into l_step_name
              from df_workflow_step
             where step_id = p_step_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20333, 'Workflow step not found: ' || p_step_id);
        end;

        select count(*)
          into l_tx_cnt
          from df_document_route dr
         where dr.source_type = 'WORKFLOW_STEP'
           and dr.source_id = p_step_id;

        if l_tx_cnt > 0 then
            raise_application_error(-20329,
                'Cannot delete workflow step "' || l_step_name || '" because ' || l_tx_cnt ||
                ' document route transaction(s) reference it. Deactivate it instead.');
        end if;

        delete from df_workflow_condition where step_id = p_step_id;
        delete from df_workflow_step where step_id = p_step_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_del_wf_step;
            raise;
    end delete_workflow_step;

    -- -------------------------------------------------------------------------
    -- Page 113 Bootstrap JSON (Fast Single-Pass Implementation)
    -- Avoids V_DF_EMPLOYEE window sorts and per-row PL/SQL calls so Page 113
    -- loads in milliseconds even on large HR EMPLOYEES tables.
    -- -------------------------------------------------------------------------
    function get_p113_bootstrap_json return clob is
        l_json_clob clob;
        l_cur_emp   number;

        l_def_id    number;
        l_def_code  varchar2(30);
        l_def_name  varchar2(200);
        l_def_com   number;
        l_def_unit  number;
        l_def_loc   number;
        l_def_dept  number;
    begin
        -- Resolve default creator ONCE using direct EMPLOYEES.ID primary key lookup
        l_cur_emp := pkg_df_security.current_emp_id;
        if l_cur_emp is not null then
            begin
                select e.id, upper(e.emp_id), trim(e.f_name || ' ' || e.l_name),
                       e.com_id, e.branch_id, e.loc_id, e.dept_id
                  into l_def_id, l_def_code, l_def_name, l_def_com, l_def_unit, l_def_loc, l_def_dept
                  from employees e
                 where e.id = l_cur_emp
                   and nvl(e.status, 0) = 1;
            exception
                when no_data_found then l_def_id := null;
            end;
        end if;
        if l_def_id is null then
            begin
                select e.id, upper(e.emp_id), trim(e.f_name || ' ' || e.l_name),
                       e.com_id, e.branch_id, e.loc_id, e.dept_id
                  into l_def_id, l_def_code, l_def_name, l_def_com, l_def_unit, l_def_loc, l_def_dept
                  from employees e
                 where nvl(e.status, 0) = 1
                   and rownum = 1;
            exception
                when no_data_found then null;
            end;
        end if;

        apex_json.initialize_clob_output;
        apex_json.open_object;

        apex_json.write('page109_url', apex_page.get_url(p_page => 109));
        apex_json.write('page111_url', apex_page.get_url(p_page => 111));
        apex_json.write('page106_url', apex_page.get_url(p_page => 106));
        apex_json.write('page105_url', apex_page.get_url(p_page => 105));
        apex_json.write('page103_url', apex_page.get_url(p_page => 103));

        -- Active Document Types
        apex_json.open_array('doc_types');
        for d in (
            select type_id, type_code, type_name, is_purchase_yn, number_prefix
              from df_document_type
             where active_yn = 'Y'
             order by case when is_purchase_yn = 'Y' then 0 else 1 end, type_name
        ) loop
            apex_json.open_object;
            apex_json.write('id',             d.type_id);
            apex_json.write('code',           d.type_code);
            apex_json.write('name',           d.type_name);
            apex_json.write('is_purchase_yn', d.is_purchase_yn);
            apex_json.write('prefix',         d.number_prefix);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Active Items (capped cleanly for fast dropdown paint)
        apex_json.open_array('items');
        for i in (
            select item_id, item_code, item_name, company_code
              from df_item
             where active_yn = 'Y'
             order by item_name, item_code
             fetch first 500 rows only
        ) loop
            apex_json.open_object;
            apex_json.write('id',    i.item_id);
            apex_json.write('code',  i.item_code);
            apex_json.write('name',  i.item_name);
            apex_json.write('label', i.item_name || ' (' || i.item_code || ')' ||
                case when i.company_code is not null then ' - ' || i.company_code end);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Organization LOVs sourced directly from COMPANY, BRANCH_DEPO, and DEPARTMENTS
        apex_json.open_array('companies');
        for c in (
            select company_id, company_code, display_label
              from v_df_company
             order by display_label, company_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    c.company_id);
            apex_json.write('code',  c.company_code);
            apex_json.write('label', c.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('units');
        for u in (
            select branch_depo_id, branch_code, display_label
              from v_df_branch_depo
             order by is_depo, display_label, branch_depo_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    u.branch_depo_id);
            apex_json.write('code',  u.branch_code);
            apex_json.write('label', u.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('locations');
        for l in (
            select branch_depo_id, branch_code, display_label
              from v_df_branch_depo
             order by is_depo, display_label, branch_depo_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    l.branch_depo_id);
            apex_json.write('code',  l.branch_code);
            apex_json.write('label', l.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('departments');
        for d in (
            select department_id, department_name, display_label
              from v_df_department
             order by display_label, department_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    d.department_id);
            apex_json.write('code',  d.department_name);
            apex_json.write('label', d.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Saved Draft / Returned documents
        apex_json.open_array('drafts');
        for doc in (
            select d.document_id, d.document_no, d.subject, d.current_status,
                   dt.type_name, dt.is_purchase_yn, d.creator_emp_id,
                   upper(ce.emp_id) creator_emp_code,
                   d.total_amount, d.currency_code
              from df_document d
              join df_document_type dt on dt.type_id = d.type_id
              left join employees ce on ce.id = d.creator_emp_id
             where d.current_status in ('DRAFT', 'RETURNED')
             order by d.document_id desc
             fetch first 50 rows only
        ) loop
            apex_json.open_object;
            apex_json.write('document_id',      doc.document_id);
            apex_json.write('document_no',      doc.document_no);
            apex_json.write('subject',          doc.subject);
            apex_json.write('status',           doc.current_status);
            apex_json.write('type_name',        doc.type_name);
            apex_json.write('is_purchase_yn',   doc.is_purchase_yn);
            apex_json.write('creator_emp_id',   doc.creator_emp_id);
            apex_json.write('creator_emp_code', doc.creator_emp_code);
            apex_json.write('total_amount',     doc.total_amount);
            apex_json.write('label', '#' || doc.document_id || ' - ' || doc.subject ||
                ' [' || doc.type_name || ' / ' || doc.current_status || ']');
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_object('default_creator');
        if l_def_id is not null then
            apex_json.write('id',            l_def_id);
            apex_json.write('code',          nvl(l_def_code, to_char(l_def_id)));
            apex_json.write('label',         l_def_name || ' (' || nvl(l_def_code, to_char(l_def_id)) || ')');
            apex_json.write('company_id',    l_def_com);
            apex_json.write('unit_id',       l_def_unit);
            apex_json.write('location_id',   l_def_loc);
            apex_json.write('department_id', l_def_dept);
        end if;
        apex_json.close_object;

        apex_json.close_object;
        l_json_clob := apex_json.get_clob_output;
        apex_json.free_output;
        return l_json_clob;
    end get_p113_bootstrap_json;

    -- -------------------------------------------------------------------------
    -- Page 113 Live Route Simulation (Mode A: Saved Draft | Mode B: What-If Scenario)
    -- Executes the REAL PKG_DF_RULE + PKG_DF_ACTOR engine inside SAVEPOINT + ROLLBACK.
    -- -------------------------------------------------------------------------
    procedure simulate_route_json(p_payload in clob) is
        l_root          json_object_t;
        l_mode          varchar2(20);
        l_doc_id        number;
        l_type_id       number;
        l_creator_raw   varchar2(60);
        l_creator_emp   number;
        l_company_id    number;
        l_unit_id       number;
        l_location_id   number;
        l_dept_id       number;
        l_company_code  varchar2(30);
        l_location_code varchar2(30);
        l_item_id       number;
        l_amount        number;
        l_is_purchase   varchar2(1);
        l_type_name     varchar2(120);
        l_doc_no_prev   varchar2(120);

        l_wf_id         number;
        l_wf_err        varchar2(1000);
        l_wf_rec        v_df_workflow_admin%rowtype;
        l_rule_id       number;
        l_rule_rec      v_df_approval_rule_admin%rowtype;

        type t_sim_step is record (
            step_no             number,
            source_type         varchar2(20),
            step_name           varchar2(150),
            step_type           varchar2(20),
            action_required     varchar2(20),
            actor_type          varchar2(30),
            actor_id            varchar2(60),
            approval_limit      number,
            condition_summary   varchar2(1000),
            eval_status         varchar2(20), -- INCLUDED, SKIPPED, ERROR
            eval_reason         varchar2(1000),
            resolved_emp_id     number,
            resolved_emp_code   varchar2(30),
            resolved_emp_name   varchar2(200),
            resolved_role       varchar2(120),
            delegated_from      number,
            delegated_from_code varchar2(30),
            delegated_name      varchar2(200),
            is_final_yn         varchar2(1)
        );
        type t_sim_tab is table of t_sim_step index by pls_integer;
        l_steps         t_sim_tab;
        l_cnt           pls_integer := 0;
        l_inc_cnt       pls_integer := 0;
        l_skip_cnt      pls_integer := 0;
        l_err_cnt       pls_integer := 0;
        l_last_inc_idx  pls_integer := 0;

        type t_emp_seen is table of boolean index by pls_integer;
        l_seen_emps     t_emp_seen;

        l_cond_ok       varchar2(1);
        l_cond_text     varchar2(1000);
        l_emp_id        number;
        l_emp_code      varchar2(30);
        l_role_id       number;
        l_del_from      number;
        l_del_code      varchar2(30);
        l_emp_name      varchar2(200);
        l_del_name      varchar2(200);
        l_role_name     varchar2(120);
        l_doc_creator   number;
        l_doc_creator_cd varchar2(30);
        l_doc_creator_nm varchar2(200);
        l_doc_amount    number;

        procedure lookup_emp_info(p_id in number, p_code out varchar2, p_name out varchar2) is
        begin
            if p_id is null then
                p_code := null;
                p_name := null;
                return;
            end if;
            select upper(e.emp_id), trim(e.f_name || ' ' || e.l_name)
              into p_code, p_name
              from employees e
             where e.id = p_id;
            p_code := nvl(p_code, to_char(p_id));
            p_name := nvl(p_name, p_code);
        exception
            when no_data_found then
                p_code := to_char(p_id);
                p_name := to_char(p_id);
        end;

        procedure lookup_role_name(p_rid in number, p_name out varchar2) is
        begin
            if p_rid is null then
                p_name := null;
                return;
            end if;
            select role_name into p_name from df_role where role_id = p_rid;
        exception
            when no_data_found then p_name := null;
        end;

        procedure evaluate_candidate(
            p_step_no        number,
            p_source_type    varchar2,
            p_step_name      varchar2,
            p_step_type      varchar2,
            p_action_req     varchar2,
            p_actor_type     varchar2,
            p_actor_id       varchar2,
            p_approval_limit number,
            p_cond_summary   varchar2,
            p_cond_ok        varchar2
        ) is
            l_rec t_sim_step;
        begin
            l_rec.step_no           := p_step_no;
            l_rec.source_type       := p_source_type;
            l_rec.step_name         := p_step_name;
            l_rec.step_type         := p_step_type;
            l_rec.action_required   := p_action_req;
            l_rec.actor_type        := p_actor_type;
            l_rec.actor_id          := p_actor_id;
            l_rec.approval_limit    := p_approval_limit;
            l_rec.condition_summary := p_cond_summary;
            l_rec.is_final_yn       := 'N';

            if p_cond_ok = 'N' then
                l_rec.eval_status := 'SKIPPED';
                l_rec.eval_reason := 'Step condition(s) did not match this document.';
                l_skip_cnt := l_skip_cnt + 1;
            else
                begin
                    l_emp_id := pkg_df_actor.resolve_actor(
                        p_actor_type            => p_actor_type,
                        p_actor_id              => p_actor_id,
                        p_document_id           => l_doc_id,
                        p_role_id               => l_role_id,
                        p_delegated_from_emp_id => l_del_from);
                    lookup_emp_info(l_emp_id, l_emp_code, l_emp_name);
                    lookup_emp_info(l_del_from, l_del_code, l_del_name);
                    lookup_role_name(l_role_id, l_role_name);

                    l_rec.resolved_emp_id     := l_emp_id;
                    l_rec.resolved_emp_code   := l_emp_code;
                    l_rec.resolved_emp_name   := l_emp_name;
                    l_rec.resolved_role       := l_role_name;
                    l_rec.delegated_from      := l_del_from;
                    l_rec.delegated_from_code := l_del_code;
                    l_rec.delegated_name      := l_del_name;

                    if l_emp_id = l_doc_creator then
                        l_rec.eval_status := 'SKIPPED';
                        l_rec.eval_reason := 'Resolved actor is the document creator (creator cannot approve own document).';
                        l_skip_cnt := l_skip_cnt + 1;
                    elsif l_seen_emps.exists(l_emp_id) then
                        l_rec.eval_status := 'SKIPPED';
                        l_rec.eval_reason := 'Duplicate approver (' || l_emp_code || ') already included in an earlier step.';
                        l_skip_cnt := l_skip_cnt + 1;
                    else
                        l_rec.eval_status := 'INCLUDED';
                        l_rec.eval_reason := case
                            when l_del_from is not null then
                                'Delegated from ' || nvl(l_del_name, l_del_code) || ' (' || l_del_code || ').'
                            else
                                'Active route step.'
                        end;
                        l_seen_emps(l_emp_id) := true;
                        l_inc_cnt := l_inc_cnt + 1;
                        l_last_inc_idx := l_cnt + 1;
                    end if;
                exception
                    when others then
                        l_rec.eval_status := 'ERROR';
                        l_rec.eval_reason := regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', '');
                        l_err_cnt := l_err_cnt + 1;
                end;
            end if;

            l_cnt := l_cnt + 1;
            l_steps(l_cnt) := l_rec;
        end evaluate_candidate;
    begin
        savepoint sp_sim_route;

        l_root := json_object_t.parse(p_payload);
        l_mode := upper(nvl(json_str(l_root, 'mode'), 'SCENARIO'));

        if l_mode = 'DRAFT' then
            l_doc_id := json_num(l_root, 'document_id', 'Draft Document');
            if l_doc_id is null then
                raise_application_error(-20330, 'Select a saved draft document to preview.');
            end if;
            select d.type_id, d.creator_emp_id, nvl(d.total_amount, 0),
                   d.company_id, d.location_id, d.company_code, d.location_code,
                   dt.is_purchase_yn, dt.type_name
              into l_type_id, l_doc_creator, l_doc_amount,
                   l_company_id, l_location_id, l_company_code, l_location_code,
                   l_is_purchase, l_type_name
              from df_document d
              join df_document_type dt on dt.type_id = d.type_id
             where d.document_id = l_doc_id;
        else
            l_type_id       := json_num(l_root, 'type_id', 'Document Type');
            l_creator_raw   := trim(json_str(l_root, 'creator_emp_id'));
            if l_creator_raw is not null then
                if regexp_like(l_creator_raw, '^\d+$') then
                    l_creator_emp := to_number(l_creator_raw);
                else
                    begin
                        select e.id into l_creator_emp
                          from employees e
                         where upper(e.emp_id) = upper(l_creator_raw)
                           and nvl(e.status, 0) = 1
                           and rownum = 1;
                    exception
                        when no_data_found then
                            raise_application_error(-20332, 'Active applicant employee not found: ' || l_creator_raw);
                    end;
                end if;
            end if;
            l_company_id    := json_num(l_root, 'company_id', 'Company');
            l_unit_id       := json_num(l_root, 'unit_id', 'Unit');
            l_location_id   := json_num(l_root, 'location_id', 'Location');
            l_dept_id       := json_num(l_root, 'department_id', 'Department');
            l_company_code  := upper(json_str(l_root, 'company_code'));
            l_location_code := upper(json_str(l_root, 'location_code'));
            l_item_id       := json_num(l_root, 'item_id', 'Item');
            l_amount        := nvl(json_num(l_root, 'total_amount', 'Approx. Amount'), 0);

            if l_type_id is null then
                raise_application_error(-20331, 'Document Type is required.');
            end if;
            if l_creator_emp is null then
                raise_application_error(-20332, 'Applicant / Creator Employee is required.');
            end if;

            select is_purchase_yn, type_name
              into l_is_purchase, l_type_name
              from df_document_type
             where type_id = l_type_id;

            pkg_df_document.create_document(
                p_type_id         => l_type_id,
                p_subject         => 'Route Simulation Preview',
                p_body_clob       => to_clob('Temporary rolled-back simulation.'),
                p_creator_emp_id  => l_creator_emp,
                p_department_id   => l_dept_id,
                p_unit_id         => l_unit_id,
                p_company_id      => l_company_id,
                p_location_id     => l_location_id,
                p_company_code    => l_company_code,
                p_location_code   => l_location_code,
                p_total_amount    => l_amount,
                p_document_id     => l_doc_id);

            if l_is_purchase = 'Y' and l_item_id is not null then
                pkg_df_document.save_purchase(
                    p_document_id     => l_doc_id,
                    p_emp_id          => l_creator_emp,
                    p_primary_item_id => l_item_id,
                    p_purchase_type   => 'PRE_PROCUREMENT',
                    p_total_amount    => l_amount,
                    p_currency_code   => 'BDT');
            end if;

            select creator_emp_id, nvl(total_amount, 0),
                   company_id, location_id, company_code, location_code
              into l_doc_creator, l_doc_amount,
                   l_company_id, l_location_id, l_company_code, l_location_code
              from df_document
             where document_id = l_doc_id;
        end if;

        lookup_emp_info(l_doc_creator, l_doc_creator_cd, l_doc_creator_nm);

        -- Preview Document Number (rolled back at end)
        begin
            l_doc_no_prev := pkg_df_document.generate_document_no(
                p_type_id       => l_type_id,
                p_company_id    => l_company_id,
                p_location_id   => l_location_id,
                p_company_code  => l_company_code,
                p_location_code => l_location_code);
        exception
            when others then
                l_doc_no_prev := 'Not configured (' || regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', '') || ')';
        end;

        -- Resolve matching Workflow
        begin
            l_wf_id := pkg_df_rule.find_workflow(l_doc_id);
            select * into l_wf_rec from v_df_workflow_admin where workflow_id = l_wf_id;
        exception
            when others then
                l_wf_id  := null;
                l_wf_err := regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', '');
        end;

        -- Evaluate Fixed Steps + Cumulative Approval Rule Steps
        if l_wf_id is not null then
            for s in (
                select *
                  from df_workflow_step
                 where workflow_id = l_wf_id
                   and active_yn = 'Y'
                 order by step_no
            ) loop
                select listagg(
                         c.field_name || ' ' || c.operator_code || ' ' || c.value1 ||
                         case when c.operator_code = 'BETWEEN' then ' AND ' || c.value2 end,
                         ' AND ') within group (order by c.condition_no)
                  into l_cond_text
                  from df_workflow_condition c
                 where c.step_id = s.step_id
                   and c.active_yn = 'Y';

                l_cond_ok := pkg_df_rule.step_applies(s.step_id, l_doc_id);

                evaluate_candidate(
                    p_step_no        => s.step_no,
                    p_source_type    => 'WORKFLOW_STEP',
                    p_step_name      => s.step_name,
                    p_step_type      => s.step_type,
                    p_action_req     => s.action_required,
                    p_actor_type     => s.actor_type,
                    p_actor_id       => case when s.actor_type = 'EMPLOYEE' then coalesce(to_char(s.actor_emp_id), s.actor_id) else s.actor_id end,
                    p_approval_limit => null,
                    p_cond_summary   => l_cond_text,
                    p_cond_ok        => l_cond_ok);
            end loop;

            l_rule_id := pkg_df_rule.find_approval_rule(l_doc_id, l_wf_id);
            if l_rule_id is not null then
                select * into l_rule_rec from v_df_approval_rule_admin where rule_id = l_rule_id;

                for s in (
                    select *
                      from df_approval_rule_step
                     where rule_id = l_rule_id
                       and active_yn = 'Y'
                     order by step_no
                ) loop
                    evaluate_candidate(
                        p_step_no        => s.step_no,
                        p_source_type    => 'APPROVAL_RULE',
                        p_step_name      => s.step_name,
                        p_step_type      => 'APPROVAL',
                        p_action_req     => s.action_required,
                        p_actor_type     => s.actor_type,
                        p_actor_id       => case when s.actor_type = 'EMPLOYEE' then coalesce(to_char(s.actor_emp_id), s.actor_id) else s.actor_id end,
                        p_approval_limit => s.approval_limit,
                        p_cond_summary   => case
                            when s.approval_limit is null then 'Unlimited / Final Tier'
                            else 'Cumulative ceiling <= ' || to_char(s.approval_limit, 'FM999G999G999G990')
                        end,
                        p_cond_ok        => 'Y');

                    exit when s.approval_limit is null or l_doc_amount <= s.approval_limit;
                end loop;
            end if;

            if l_last_inc_idx > 0 then
                l_steps(l_last_inc_idx).is_final_yn     := 'Y';
                l_steps(l_last_inc_idx).step_type       := 'FINAL_APPROVAL';
                l_steps(l_last_inc_idx).action_required := 'APPROVE';
            end if;
        end if;

        -- Roll back temporary simulation rows BEFORE emitting response
        rollback to sp_sim_route;

        -- Emit structured JSON result
        apex_json.open_object;
        apex_json.write('ok', true);
        apex_json.write('mode', l_mode);
        apex_json.write('type_name', l_type_name);
        apex_json.write('is_purchase_yn', l_is_purchase);
        apex_json.write('creator_emp_id', l_doc_creator);
        apex_json.write('creator_emp_code', l_doc_creator_cd);
        apex_json.write('creator_emp_name', l_doc_creator_nm);
        apex_json.write('total_amount', l_doc_amount);
        apex_json.write('preview_doc_no', l_doc_no_prev);
        apex_json.write('included_count', l_inc_cnt);
        apex_json.write('skipped_count',  l_skip_cnt);
        apex_json.write('error_count',    l_err_cnt);
        apex_json.write('ready_to_submit', (l_wf_id is not null and l_inc_cnt > 0 and l_err_cnt = 0));

        if l_wf_id is not null then
            apex_json.open_object('matched_workflow');
            apex_json.write('workflow_id',       l_wf_rec.workflow_id);
            apex_json.write('workflow_code',     l_wf_rec.workflow_code);
            apex_json.write('workflow_name',     l_wf_rec.workflow_name);
            apex_json.write('version_no',        l_wf_rec.version_no);
            apex_json.write('scope_specificity', l_wf_rec.scope_specificity);
            apex_json.write('scope_summary',     l_wf_rec.scope_summary);
            apex_json.write('priority_no',       l_wf_rec.priority_no);
            apex_json.close_object;
        else
            apex_json.write('workflow_error', l_wf_err);
        end if;

        if l_rule_id is not null then
            apex_json.open_object('matched_rule');
            apex_json.write('rule_id',           l_rule_rec.rule_id);
            apex_json.write('rule_name',         l_rule_rec.rule_name);
            apex_json.write('scope_specificity', l_rule_rec.scope_specificity);
            apex_json.write('scope_summary',     l_rule_rec.scope_summary);
            apex_json.write('active_step_count', l_rule_rec.active_step_count);
            apex_json.close_object;
        end if;

        apex_json.open_array('steps');
        for i in 1 .. l_cnt loop
            apex_json.open_object;
            apex_json.write('step_no',             l_steps(i).step_no);
            apex_json.write('source_type',         l_steps(i).source_type);
            apex_json.write('step_name',           l_steps(i).step_name);
            apex_json.write('step_type',           l_steps(i).step_type);
            apex_json.write('action_required',     l_steps(i).action_required);
            apex_json.write('actor_type',          l_steps(i).actor_type);
            apex_json.write('actor_id',            l_steps(i).actor_id);
            apex_json.write('actor_label',         fmt_actor_label(l_steps(i).actor_type, l_steps(i).actor_id));
            apex_json.write('approval_limit',      l_steps(i).approval_limit);
            apex_json.write('condition_summary',   l_steps(i).condition_summary);
            apex_json.write('eval_status',         l_steps(i).eval_status);
            apex_json.write('eval_reason',         l_steps(i).eval_reason);
            apex_json.write('resolved_emp_id',     l_steps(i).resolved_emp_id);
            apex_json.write('resolved_emp_code',   l_steps(i).resolved_emp_code);
            apex_json.write('resolved_emp_name',   l_steps(i).resolved_emp_name);
            apex_json.write('resolved_role',       l_steps(i).resolved_role);
            apex_json.write('delegated_from',      l_steps(i).delegated_from);
            apex_json.write('delegated_from_code', l_steps(i).delegated_from_code);
            apex_json.write('delegated_name',      l_steps(i).delegated_name);
            apex_json.write('is_final_yn',         l_steps(i).is_final_yn);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.close_object;
    exception
        when others then
            rollback to sp_sim_route;
            raise;
    end simulate_route_json;

end pkg_df_step_preview_api;
/

-- =============================================================================
-- BEGIN: 18_item_expert_api.sql
-- =============================================================================
-- =============================================================================
-- Items and Item Experts Master Setup API (Oracle 19c / APEX 21.2 - Page 103)
-- Objects created:
--   1. V_DF_ITEM_ADMIN         (item master view with expert/usage counts)
--   2. V_DF_ITEM_EXPERT_ADMIN  (item expert view with specificity, status, HR status)
--   3. PKG_DF_ITEM_EXPERT_API  (pure DB validation, JSON providers, atomic DML)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - UI markup lives in apex_page_103_items_experts/p103_items_experts_html.sql.
--   - AJAX callbacks live in apex_page_103_items_experts/p103_items_experts_ajax.sql.
--   - Styles live in apex_page_103_items_experts/p103_items_experts.css.
--   - Client JS lives in apex_page_103_items_experts/p103_items_experts_global.js
--     and apex_page_103_items_experts/p103_items_experts_init.js.
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace view v_df_item_admin as
select i.item_id,
       i.item_code,
       i.item_name,
       i.category_id,
       i.category_code,
       i.department_id,
       coalesce(i.department_code, trim(dep.dept_name)) department_code,
       trim(dep.dept_name) department_name,
       i.company_id,
       coalesce(i.company_code, trim(co.code)) company_code,
       trim(co.name) company_name,
       i.unit_id,
       coalesce(i.unit_code, trim(br.code)) unit_code,
       trim(br.name) unit_name,
       i.legacy_item_id,
       i.active_yn,
       case
           when i.company_id is null
            and i.unit_id is null
            and i.department_id is null
           then 'All Org Units'
           else ltrim(
               case when i.company_id is not null
                    then ' / Co:' || coalesce(trim(co.code), i.company_code, trim(co.name), to_char(i.company_id)) end ||
               case when i.unit_id is not null
                    then ' / Br:' || coalesce(trim(br.name), trim(br.code), i.unit_code, to_char(i.unit_id)) end ||
               case when i.department_id is not null
                    then ' / Dept:' || coalesce(trim(dep.dept_name), i.department_code, to_char(i.department_id)) end,
               ' /')
       end org_summary,
       (select count(*)
          from df_item_expert ie
         where ie.item_id = i.item_id
           and ie.active_yn = 'Y'
           and trunc(sysdate) between ie.effective_from and nvl(ie.effective_to, date '2999-12-31')) current_expert_count,
       (select count(*)
          from df_item_expert ie
         where ie.item_id = i.item_id
           and ie.active_yn = 'Y'
           and ie.primary_yn = 'Y'
           and trunc(sysdate) between ie.effective_from and nvl(ie.effective_to, date '2999-12-31')) current_primary_count,
       (select count(*)
          from df_item_expert ie
         where ie.item_id = i.item_id) total_expert_count,
       (select count(*)
          from df_approval_rule r
         where r.item_id = i.item_id) rule_count,
       ((select count(*) from df_purchase p where p.primary_item_id = i.item_id) +
        (select count(*) from df_purchase_item pi where pi.item_id = i.item_id)) purchase_usage_count,
       case
           when exists (select 1 from df_purchase p where p.primary_item_id = i.item_id)
             or exists (select 1 from df_purchase_item pi where pi.item_id = i.item_id)
             or exists (select 1 from df_approval_rule r where r.item_id = i.item_id)
             or exists (select 1 from df_item_expert ie where ie.item_id = i.item_id)
             or exists (select 1 from df_workflow_condition c
                         where c.field_name = 'ITEM_ID'
                           and (c.value1 = to_char(i.item_id)
                             or c.value2 = to_char(i.item_id)
                             or instr(',' || replace(c.value1, ' ', '') || ',', ',' || to_char(i.item_id) || ',') > 0))
           then 'N'
           else 'Y'
       end can_delete_yn,
       i.created_by,
       i.created_at
  from df_item i
  left join company co on co.id = i.company_id
  left join branch_depo br on br.id = i.unit_id
  left join departments dep on dep.id = i.department_id;

create or replace view v_df_item_expert_admin as
select ie.item_expert_id,
       ie.item_id,
       i.item_code,
       i.item_name,
       i.category_id,
       i.category_code,
       i.active_yn item_active_yn,
       ie.emp_id,
       upper(e.emp_id) emp_code,
       trim(e.f_name || ' ' || e.l_name) employee_name,
       trim(des.designation) designation_name,
       trim(edep.dept_name) emp_department_name,
       e.email,
       e.mobile,
       case when nvl(e.status, 0) = 1 then 'Y' else 'N' end emp_active_yn,
       ie.company_id,
       coalesce(ie.company_code, trim(co.code)) company_code,
       trim(co.name) company_name,
       ie.unit_id,
       coalesce(ie.unit_code, trim(br.code)) unit_code,
       trim(br.name) unit_name,
       ie.location_id,
       coalesce(ie.location_code, trim(loc.code)) location_code,
       trim(loc.name) location_name,
       ie.primary_yn,
       ie.priority_no,
       ie.effective_from,
       ie.effective_to,
       ie.active_yn,
       (case when ie.company_id is not null then 1 else 0 end +
        case when ie.unit_id is not null then 1 else 0 end +
        case when ie.location_id is not null then 1 else 0 end) scope_specificity,
       case
           when ie.company_id is null
            and ie.unit_id is null
            and ie.location_id is null
           then 'Global (All Locations)'
           else ltrim(
               case when ie.company_id is not null
                    then ' / Co:' || coalesce(trim(co.code), ie.company_code, trim(co.name), to_char(ie.company_id)) end ||
               case when ie.unit_id is not null
                    then ' / Br:' || coalesce(trim(br.name), trim(br.code), ie.unit_code, to_char(ie.unit_id)) end ||
               case when ie.location_id is not null
                    then ' / Loc:' || coalesce(trim(loc.name), trim(loc.code), ie.location_code, to_char(ie.location_id)) end,
               ' /')
       end scope_summary,
       case
           when ie.active_yn = 'N' then 'INACTIVE'
           when trunc(sysdate) < ie.effective_from then 'FUTURE'
           when ie.effective_to is not null and trunc(sysdate) > ie.effective_to then 'EXPIRED'
           else 'CURRENT'
       end effective_status,
       (select count(*)
          from df_document_route dr
          join df_document d on d.document_id = dr.document_id
          join df_purchase p on p.document_id = d.document_id
         where p.primary_item_id = ie.item_id
           and (dr.assigned_emp_id = ie.emp_id or dr.delegated_from_emp_id = ie.emp_id)
           and (ie.company_id is null or ie.company_id = d.company_id)
           and (ie.unit_id is null or ie.unit_id = d.unit_id)
           and (ie.location_id is null or ie.location_id = d.location_id)) tx_usage_count,
       case
           when exists (
               select 1
                 from df_document_route dr
                 join df_document d on d.document_id = dr.document_id
                 join df_purchase p on p.document_id = d.document_id
                where p.primary_item_id = ie.item_id
                  and (dr.assigned_emp_id = ie.emp_id or dr.delegated_from_emp_id = ie.emp_id)
                  and (ie.company_id is null or ie.company_id = d.company_id)
                  and (ie.unit_id is null or ie.unit_id = d.unit_id)
                  and (ie.location_id is null or ie.location_id = d.location_id)
           ) then 'N'
           else 'Y'
       end can_delete_yn,
       ie.created_by,
       ie.created_at
  from df_item_expert ie
  join df_item i on i.item_id = ie.item_id
  left join employees e on e.id = ie.emp_id
  left join designations des on des.id = e.desig_id
  left join departments edep on edep.id = e.dept_id
  left join company co on co.id = ie.company_id
  left join branch_depo br on br.id = ie.unit_id
  left join branch_depo loc on loc.id = ie.location_id;

create or replace package pkg_df_item_expert_api authid definer as
    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN
    procedure emit_clob(p_clob in clob);

    -- Server-side validations
    procedure validate_item(p_item_id in number);
    procedure validate_item_expert(p_item_expert_id in number);

    -- Page 103 initial bootstrap JSON (KPIs, items, experts, LOVs, URLs)
    function get_page_bootstrap_json return clob;

    -- JSON writers for APEX Ajax Callbacks
    procedure write_dashboard_data_json;
    procedure write_employee_search_json(p_query in varchar2);

    -- Transactional Item operations
    procedure save_item_json(
        p_payload in  clob,
        p_item_id out number
    );

    procedure toggle_item_active(
        p_item_id   in number,
        p_target_yn in varchar2
    );

    procedure delete_item(
        p_item_id in number,
        p_emp_id  in number default null
    );

    -- Transactional Item Expert operations
    procedure save_item_expert_json(
        p_payload        in  clob,
        p_item_expert_id out number
    );

    procedure toggle_item_expert_active(
        p_item_expert_id in number,
        p_target_yn      in varchar2
    );

    procedure promote_expert_primary(
        p_item_expert_id in number
    );

    procedure delete_item_expert(
        p_item_expert_id in number,
        p_emp_id         in number default null
    );
end pkg_df_item_expert_api;
/

create or replace package body pkg_df_item_expert_api as

    -- -------------------------------------------------------------------------
    -- Internal JSON parsing helpers (Oracle 19c JSON_OBJECT_T)
    -- -------------------------------------------------------------------------
    function json_str(p_obj in json_object_t, p_key in varchar2) return varchar2 is
        l_elem json_element_t;
    begin
        if not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_string then
            return trim(p_obj.get_string(p_key));
        end if;
        return trim(l_elem.to_string);
    end json_str;

    function json_num(
        p_obj        in json_object_t,
        p_key        in varchar2,
        p_field_name in varchar2
    ) return number is
        l_elem json_element_t;
        l_raw  varchar2(200);
    begin
        if not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_number then
            return p_obj.get_number(p_key);
        end if;
        l_raw := trim(replace(p_obj.get_string(p_key), ',', ''));
        if l_raw is null then
            return null;
        end if;
        return to_number(l_raw, '999999999999999999999999D9999999999', 'NLS_NUMERIC_CHARACTERS=''.,''');
    exception
        when value_error then
            begin
                return to_number(l_raw);
            exception
                when value_error then
                    raise_application_error(-20401, p_field_name || ' must be a valid number.');
            end;
    end json_num;

    function json_date(
        p_obj        in json_object_t,
        p_key        in varchar2,
        p_field_name in varchar2
    ) return date is
        l_raw varchar2(50);
    begin
        l_raw := json_str(p_obj, p_key);
        if l_raw is null then
            return null;
        end if;
        return to_date(substr(l_raw, 1, 10), 'YYYY-MM-DD');
    exception
        when others then
            raise_application_error(-20402, p_field_name || ' must be a valid date (YYYY-MM-DD).');
    end json_date;

    -- -------------------------------------------------------------------------
    -- Safe CLOB streaming helper
    -- -------------------------------------------------------------------------
    procedure emit_clob(p_clob in clob) is
        l_len    pls_integer := nvl(dbms_lob.getlength(p_clob), 0);
        l_offset pls_integer := 1;
        l_chunk  pls_integer := 8000;
    begin
        while l_offset <= l_len loop
            sys.htp.prn(dbms_lob.substr(p_clob, l_chunk, l_offset));
            l_offset := l_offset + l_chunk;
        end loop;
    end emit_clob;

    -- -------------------------------------------------------------------------
    -- Server-side Item Validation
    -- -------------------------------------------------------------------------
    procedure validate_item(p_item_id in number) is
        l_item df_item%rowtype;
        l_dup  number;
    begin
        select *
          into l_item
          from df_item
         where item_id = p_item_id;

        if trim(l_item.item_code) is null then
            raise_application_error(-20410, 'Item Code is required.');
        end if;

        if not regexp_like(l_item.item_code, '^[A-Z0-9][A-Z0-9_./-]{1,59}$') then
            raise_application_error(-20411,
                'Item Code must be 2-60 characters using uppercase letters, digits, underscore (_), hyphen (-), slash (/), or dot (.).');
        end if;

        if trim(l_item.item_name) is null then
            raise_application_error(-20412, 'Item Name is required.');
        end if;

        if l_item.active_yn not in ('Y', 'N') then
            raise_application_error(-20413, 'Item Active flag must be Y or N.');
        end if;

        select count(*)
          into l_dup
          from df_item x
         where x.item_id <> l_item.item_id
           and upper(x.item_code) = upper(l_item.item_code);

        if l_dup > 0 then
            raise_application_error(-20414,
                'Another item already uses Item Code "' || l_item.item_code || '".');
        end if;
    exception
        when no_data_found then
            raise_application_error(-20415, 'Item not found: ' || p_item_id);
    end validate_item;

    -- -------------------------------------------------------------------------
    -- Server-side Item Expert Validation
    -- Mirrors PKG_DF_ACTOR.GET_ITEM_EXPERT resolution rules:
    --   specificity DESC -> primary_yn DESC -> priority_no ASC -> effective_from DESC
    -- -------------------------------------------------------------------------
    procedure validate_item_expert(p_item_expert_id in number) is
        l_ie        df_item_expert%rowtype;
        l_item_cnt  number;
        l_emp_cnt   number;
        l_same_emp  number;
        l_tie_cnt   number;
    begin
        select *
          into l_ie
          from df_item_expert
         where item_expert_id = p_item_expert_id;

        if l_ie.item_id is null then
            raise_application_error(-20420, 'Item is required.');
        end if;

        select count(*)
          into l_item_cnt
          from df_item
         where item_id = l_ie.item_id;

        if l_item_cnt = 0 then
            raise_application_error(-20421, 'Selected Item does not exist.');
        end if;

        if l_ie.emp_id is null then
            raise_application_error(-20422, 'Expert Employee is required.');
        end if;

        if l_ie.primary_yn not in ('Y', 'N') then
            raise_application_error(-20423, 'Primary flag must be Y or N.');
        end if;

        if l_ie.priority_no is null or l_ie.priority_no < 1 or l_ie.priority_no <> trunc(l_ie.priority_no) then
            raise_application_error(-20424, 'Priority Number must be a whole number of at least 1.');
        end if;

        if l_ie.effective_from is null then
            raise_application_error(-20425, 'Effective From date is required.');
        end if;

        if l_ie.effective_to is not null and l_ie.effective_to < l_ie.effective_from then
            raise_application_error(-20426, 'Effective To cannot be earlier than Effective From.');
        end if;

        if l_ie.active_yn not in ('Y', 'N') then
            raise_application_error(-20427, 'Active flag must be Y or N.');
        end if;

        -- Validate active HR employee (matches DF_ITEM_EXPERT_EMPLOYEE_CK trigger)
        select count(*)
          into l_emp_cnt
          from employees e
         where e.id = l_ie.emp_id
           and nvl(e.status, 0) = 1;

        if l_emp_cnt <> 1 then
            raise_application_error(-20428,
                'Employee ID "' || l_ie.emp_id || '" must match one active row in EMPLOYEES.');
        end if;

        if l_ie.active_yn = 'Y' then
            -- Guard 1: Same employee cannot be assigned twice to the same item, exact scope, and overlapping dates
            select count(*)
              into l_same_emp
              from df_item_expert x
             where x.item_expert_id <> l_ie.item_expert_id
               and x.item_id = l_ie.item_id
               and x.emp_id = l_ie.emp_id
               and x.active_yn = 'Y'
               and nvl(x.company_id, -1)  = nvl(l_ie.company_id, -1)
               and nvl(x.unit_id, -1)     = nvl(l_ie.unit_id, -1)
               and nvl(x.location_id, -1) = nvl(l_ie.location_id, -1)
               and nvl(x.effective_to, date '2999-12-31') >= l_ie.effective_from
               and nvl(l_ie.effective_to, date '2999-12-31') >= x.effective_from;

            if l_same_emp > 0 then
                raise_application_error(-20429,
                    'Employee ID "' || l_ie.emp_id ||
                    '" already has an overlapping active assignment for this item and exact organizational scope.');
            end if;

            -- Guard 2: Prevent ambiguous resolution ties (same item, exact scope, same Primary/Backup tier, same Priority, overlapping dates)
            select count(*)
              into l_tie_cnt
              from df_item_expert x
             where x.item_expert_id <> l_ie.item_expert_id
               and x.item_id = l_ie.item_id
               and x.active_yn = 'Y'
               and x.primary_yn = l_ie.primary_yn
               and x.priority_no = l_ie.priority_no
               and nvl(x.company_id, -1)  = nvl(l_ie.company_id, -1)
               and nvl(x.unit_id, -1)     = nvl(l_ie.unit_id, -1)
               and nvl(x.location_id, -1) = nvl(l_ie.location_id, -1)
               and nvl(x.effective_to, date '2999-12-31') >= l_ie.effective_from
               and nvl(l_ie.effective_to, date '2999-12-31') >= x.effective_from;

            if l_tie_cnt > 0 then
                if l_ie.primary_yn = 'Y' then
                    raise_application_error(-20430,
                        'Another active Primary expert already exists for this exact scope, priority (' ||
                        l_ie.priority_no || '), and overlapping dates. Mark one as Backup, adjust Priority, or end-date the previous assignment.');
                else
                    raise_application_error(-20431,
                        'Another active Backup expert already exists for this exact scope, priority (' ||
                        l_ie.priority_no || '), and overlapping dates. Use a distinct Priority number (e.g. 110, 120).');
                end if;
            end if;
        end if;
    exception
        when no_data_found then
            raise_application_error(-20432, 'Item expert assignment not found: ' || p_item_expert_id);
    end validate_item_expert;

    -- -------------------------------------------------------------------------
    -- Internal JSON writer for KPIs, Items, Experts, and Categories
    -- -------------------------------------------------------------------------
    procedure write_dashboard_data_json is
        l_total_items       number := 0;
        l_active_items      number := 0;
        l_uncovered_items   number := 0;
        l_current_experts   number := 0;
        l_primary_experts   number := 0;
        l_non_curr_experts  number := 0;
    begin
        select count(*),
               count(case when active_yn = 'Y' then 1 end),
               count(case when active_yn = 'Y' and current_expert_count = 0 then 1 end)
          into l_total_items, l_active_items, l_uncovered_items
          from v_df_item_admin;

        select count(case when effective_status = 'CURRENT' then 1 end),
               count(case when effective_status = 'CURRENT' and primary_yn = 'Y' then 1 end),
               count(case when effective_status <> 'CURRENT' then 1 end)
          into l_current_experts, l_primary_experts, l_non_curr_experts
          from v_df_item_expert_admin;

        apex_json.write('is_super_admin', pkg_df_security.is_super_admin = 'Y');

        apex_json.open_object('kpis');
        apex_json.write('total_items',       l_total_items);
        apex_json.write('active_items',      l_active_items);
        apex_json.write('uncovered_items',   l_uncovered_items);
        apex_json.write('current_experts',   l_current_experts);
        apex_json.write('primary_experts',   l_primary_experts);
        apex_json.write('non_curr_experts',  l_non_curr_experts);
        apex_json.close_object;

        -- Distinct Categories LOV (derived from DF_ITEM + DF_APPROVAL_RULE)
        apex_json.open_array('categories');
        for cat in (
            select category_id, max(category_code) category_code
              from (
                    select category_id, category_code
                      from df_item
                     where category_id is not null
                    union all
                    select item_category_id, item_category_code
                      from df_approval_rule
                     where item_category_id is not null
                   )
             group by category_id
             order by category_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    cat.category_id);
            apex_json.write('code',  cat.category_code);
            apex_json.write('label', case when cat.category_code is not null
                                          then cat.category_code || ' (ID ' || cat.category_id || ')'
                                          else 'Category ' || cat.category_id end);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Items list
        apex_json.open_array('items');
        for it in (
            select *
              from v_df_item_admin
             order by case when active_yn = 'Y' then 0 else 1 end,
                      upper(item_name),
                      item_id
        ) loop
            apex_json.open_object;
            apex_json.write('item_id',               it.item_id);
            apex_json.write('item_code',             it.item_code);
            apex_json.write('item_name',             it.item_name);
            apex_json.write('category_id',           it.category_id);
            apex_json.write('category_code',         it.category_code);
            apex_json.write('department_id',         it.department_id);
            apex_json.write('department_code',       it.department_code);
            apex_json.write('company_id',            it.company_id);
            apex_json.write('company_code',          it.company_code);
            apex_json.write('unit_id',               it.unit_id);
            apex_json.write('unit_code',             it.unit_code);
            apex_json.write('legacy_item_id',        it.legacy_item_id);
            apex_json.write('active_yn',             it.active_yn);
            apex_json.write('org_summary',           it.org_summary);
            apex_json.write('current_expert_count',  it.current_expert_count);
            apex_json.write('current_primary_count', it.current_primary_count);
            apex_json.write('total_expert_count',    it.total_expert_count);
            apex_json.write('rule_count',            it.rule_count);
            apex_json.write('purchase_usage_count',  it.purchase_usage_count);
            apex_json.write('can_delete_yn',         it.can_delete_yn);
            apex_json.write('created_by',            it.created_by);
            apex_json.write('created_at',            to_char(it.created_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- All Item Experts (ordered by runtime resolution precedence)
        apex_json.open_array('experts');
        for ex in (
            select *
              from v_df_item_expert_admin
             order by item_id,
                      case effective_status
                          when 'CURRENT'  then 1
                          when 'FUTURE'   then 2
                          when 'INACTIVE' then 3
                          else 4
                      end,
                      scope_specificity desc,
                      primary_yn desc,
                      priority_no asc,
                      effective_from desc,
                      item_expert_id asc
        ) loop
            apex_json.open_object;
            apex_json.write('item_expert_id',      ex.item_expert_id);
            apex_json.write('item_id',             ex.item_id);
            apex_json.write('item_code',           ex.item_code);
            apex_json.write('item_name',           ex.item_name);
            apex_json.write('item_active_yn',      ex.item_active_yn);
            apex_json.write('emp_id',              ex.emp_id);
            apex_json.write('emp_code',            nvl(ex.emp_code, to_char(ex.emp_id)));
            apex_json.write('employee_name',       nvl(ex.employee_name, nvl(ex.emp_code, to_char(ex.emp_id))));
            apex_json.write('designation_name',    ex.designation_name);
            apex_json.write('emp_department_name', ex.emp_department_name);
            apex_json.write('email',               ex.email);
            apex_json.write('mobile',              ex.mobile);
            apex_json.write('emp_active_yn',       ex.emp_active_yn);
            apex_json.write('company_id',          ex.company_id);
            apex_json.write('company_code',        ex.company_code);
            apex_json.write('unit_id',             ex.unit_id);
            apex_json.write('unit_code',           ex.unit_code);
            apex_json.write('location_id',         ex.location_id);
            apex_json.write('location_code',       ex.location_code);
            apex_json.write('primary_yn',          ex.primary_yn);
            apex_json.write('priority_no',         ex.priority_no);
            apex_json.write('effective_from',      to_char(ex.effective_from, 'YYYY-MM-DD'));
            apex_json.write('effective_to',        to_char(ex.effective_to, 'YYYY-MM-DD'));
            apex_json.write('effective_from_disp', to_char(ex.effective_from, 'DD-Mon-YYYY'));
            apex_json.write('effective_to_disp',   case when ex.effective_to is null then 'Open-ended'
                                                        else to_char(ex.effective_to, 'DD-Mon-YYYY') end);
            apex_json.write('active_yn',           ex.active_yn);
            apex_json.write('scope_specificity',   ex.scope_specificity);
            apex_json.write('scope_summary',       ex.scope_summary);
            apex_json.write('effective_status',    ex.effective_status);
            apex_json.write('tx_usage_count',      ex.tx_usage_count);
            apex_json.write('can_delete_yn',       ex.can_delete_yn);
            apex_json.write('created_by',          ex.created_by);
            apex_json.write('created_at',          to_char(ex.created_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.close_object;
        end loop;
        apex_json.close_array;
    end write_dashboard_data_json;

    -- -------------------------------------------------------------------------
    -- Fast Active Employee Search (capped at 25 rows, includes Designation and Dept)
    -- -------------------------------------------------------------------------
    procedure write_employee_search_json(p_query in varchar2) is
        l_q varchar2(120) := upper(trim(p_query));
    begin
        apex_json.open_array('employees');
        if l_q is not null and length(l_q) >= 1 then
            for e in (
                select emp.id employee_id,
                       upper(emp.emp_id) emp_code,
                       trim(emp.f_name || ' ' || emp.l_name) employee_name,
                       trim(des.designation) designation_name,
                       trim(dep.dept_name) department_name,
                       emp.email,
                       emp.com_id company_id,
                       trim(co.code) company_code,
                       emp.branch_id unit_id,
                       trim(br.code) unit_code,
                       emp.loc_id location_id,
                       trim(loc.code) location_code,
                       emp.dept_id department_id
                  from employees emp
                  left join designations des on des.id = emp.desig_id
                  left join departments dep on dep.id = emp.dept_id
                  left join company co on co.id = emp.com_id
                  left join branch_depo br on br.id = emp.branch_id
                  left join branch_depo loc on loc.id = emp.loc_id
                 where nvl(emp.status, 0) = 1
                   and (to_char(emp.id) = l_q
                     or upper(emp.emp_id) like '%' || l_q || '%'
                     or upper(trim(emp.f_name || ' ' || emp.l_name)) like '%' || l_q || '%'
                     or upper(nvl(des.designation, ' ')) like '%' || l_q || '%'
                     or upper(nvl(dep.dept_name, ' ')) like '%' || l_q || '%'
                     or upper(nvl(emp.email, ' ')) like '%' || l_q || '%')
                 order by case when upper(emp.emp_id) like l_q || '%' or to_char(emp.id) = l_q then 0 else 1 end,
                          trim(emp.f_name || ' ' || emp.l_name),
                          emp.id
                 fetch first 25 rows only
            ) loop
                apex_json.open_object;
                apex_json.write('id',               e.employee_id);
                apex_json.write('code',             nvl(e.emp_code, to_char(e.employee_id)));
                apex_json.write('name',             nvl(e.employee_name, nvl(e.emp_code, to_char(e.employee_id))));
                apex_json.write('designation_name', e.designation_name);
                apex_json.write('department_name',  e.department_name);
                apex_json.write('email',            e.email);
                apex_json.write('company_id',       e.company_id);
                apex_json.write('company_code',     e.company_code);
                apex_json.write('unit_id',          e.unit_id);
                apex_json.write('unit_code',        e.unit_code);
                apex_json.write('location_id',      e.location_id);
                apex_json.write('location_code',    e.location_code);
                apex_json.write('department_id',    e.department_id);
                apex_json.close_object;
            end loop;
        end if;
        apex_json.close_array;
    end write_employee_search_json;

    -- -------------------------------------------------------------------------
    -- Page 103 Bootstrap JSON Provider (Sourced from COMPANY, BRANCH_DEPO, DEPARTMENTS)
    -- -------------------------------------------------------------------------
    function get_page_bootstrap_json return clob is
        l_json_clob clob;
    begin
        apex_json.initialize_clob_output;
        apex_json.open_object;
        apex_json.write('today',        to_char(trunc(sysdate), 'YYYY-MM-DD'));
        apex_json.write('page113_url',  apex_page.get_url(p_page => 113));
        apex_json.write('page106_url',  apex_page.get_url(p_page => 106));

        -- KPIs, Categories, Items, and Item Experts
        write_dashboard_data_json;

        -- Organization LOVs sourced directly from HR master tables
        apex_json.open_array('companies');
        for c in (
            select company_id, company_code, display_label
              from v_df_company
             order by display_label, company_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    c.company_id);
            apex_json.write('code',  c.company_code);
            apex_json.write('label', c.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('units');
        for u in (
            select branch_depo_id, branch_code, display_label
              from v_df_branch_depo
             order by is_depo, display_label, branch_depo_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    u.branch_depo_id);
            apex_json.write('code',  u.branch_code);
            apex_json.write('label', u.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('locations');
        for l in (
            select branch_depo_id, branch_code, display_label
              from v_df_branch_depo
             order by is_depo, display_label, branch_depo_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    l.branch_depo_id);
            apex_json.write('code',  l.branch_code);
            apex_json.write('label', l.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('departments');
        for d in (
            select department_id, department_name, display_label
              from v_df_department
             order by display_label, department_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    d.department_id);
            apex_json.write('code',  d.department_name);
            apex_json.write('label', d.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.close_object;
        l_json_clob := replace(apex_json.get_clob_output, '</', '<\/');
        apex_json.free_output;
        return l_json_clob;
    end get_page_bootstrap_json;

    -- -------------------------------------------------------------------------
    -- Atomic Save: Create or Update DF_ITEM
    -- -------------------------------------------------------------------------
    procedure save_item_json(
        p_payload in  clob,
        p_item_id out number
    ) is
        l_root       json_object_t;
        l_item_id    number;
        l_code       varchar2(60);
        l_name       varchar2(200);
        l_cat_id     number;
        l_cat_code   varchar2(60);
        l_dept_id    number;
        l_dept_code  varchar2(200);
        l_comp_id    number;
        l_comp_code  varchar2(30);
        l_unit_id    number;
        l_unit_code  varchar2(30);
        l_active_yn  varchar2(1);
        l_old_code   df_item.item_code%type;
        l_usage_cnt  number;
        l_user       varchar2(255) := coalesce(
                         sys_context('APEX$SESSION', 'APP_USER'),
                         sys_context('USERENV', 'SESSION_USER'),
                         user);
    begin
        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20440, 'Empty item save payload.');
        end if;

        l_root := json_object_t.parse(p_payload);

        l_item_id   := json_num(l_root, 'item_id', 'Item ID');
        l_code      := upper(substr(json_str(l_root, 'item_code'), 1, 60));
        l_name      := substr(json_str(l_root, 'item_name'), 1, 200);
        l_cat_id    := json_num(l_root, 'category_id', 'Category ID');
        l_cat_code  := upper(substr(json_str(l_root, 'category_code'), 1, 60));
        l_dept_id   := json_num(l_root, 'department_id', 'Department ID');
        l_dept_code := substr(json_str(l_root, 'department_code'), 1, 200);
        l_comp_id   := json_num(l_root, 'company_id', 'Company ID');
        l_comp_code := substr(json_str(l_root, 'company_code'), 1, 30);
        l_unit_id   := json_num(l_root, 'unit_id', 'Unit ID');
        l_unit_code := substr(json_str(l_root, 'unit_code'), 1, 30);
        l_active_yn := nvl(upper(json_str(l_root, 'active_yn')), 'Y');

        if l_cat_id is null then l_cat_code := null; end if;
        if l_dept_id is null then l_dept_code := null; end if;
        if l_comp_id is null then l_comp_code := null; end if;
        if l_unit_id is null then l_unit_code := null; end if;

        savepoint sp_save_item;

        if l_item_id is null then
            insert into df_item(
                item_code, item_name,
                category_id, category_code,
                department_id, department_code,
                company_id, company_code,
                unit_id, unit_code,
                active_yn, created_by)
            values (
                l_code, l_name,
                l_cat_id, l_cat_code,
                l_dept_id, l_dept_code,
                l_comp_id, l_comp_code,
                l_unit_id, l_unit_code,
                l_active_yn, l_user)
            returning item_id into l_item_id;
        else
            begin
                select item_code
                  into l_old_code
                  from df_item
                 where item_id = l_item_id
                   for update;
            exception
                when no_data_found then
                    raise_application_error(-20415, 'Item not found: ' || l_item_id);
            end;

            -- Protect item_code once procurement documents reference this item
            select (select count(*) from df_purchase where primary_item_id = l_item_id) +
                   (select count(*) from df_purchase_item where item_id = l_item_id)
              into l_usage_cnt
              from dual;

            if l_usage_cnt > 0 and upper(l_code) <> upper(l_old_code) then
                raise_application_error(-20441,
                    'Item Code cannot be changed because ' || l_usage_cnt ||
                    ' procurement record(s) already reference this item.');
            end if;

            update df_item
               set item_code       = l_code,
                   item_name       = l_name,
                   category_id     = l_cat_id,
                   category_code   = l_cat_code,
                   department_id   = l_dept_id,
                   department_code = l_dept_code,
                   company_id      = l_comp_id,
                   company_code    = l_comp_code,
                   unit_id         = l_unit_id,
                   unit_code       = l_unit_code,
                   active_yn       = l_active_yn
             where item_id = l_item_id;
        end if;

        validate_item(l_item_id);
        p_item_id := l_item_id;
    exception
        when dup_val_on_index then
            rollback to sp_save_item;
            raise_application_error(-20414,
                'Item Code "' || l_code || '" already exists.');
        when others then
            rollback to sp_save_item;
            raise;
    end save_item_json;

    -- -------------------------------------------------------------------------
    -- Toggle Item Active Status
    -- -------------------------------------------------------------------------
    procedure toggle_item_active(
        p_item_id   in number,
        p_target_yn in varchar2
    ) is
        l_target varchar2(1) := upper(trim(p_target_yn));
    begin
        if l_target not in ('Y', 'N') then
            raise_application_error(-20413, 'Target active status must be Y or N.');
        end if;

        savepoint sp_toggle_item;

        update df_item
           set active_yn = l_target
         where item_id = p_item_id;

        if sql%rowcount = 0 then
            raise_application_error(-20415, 'Item not found: ' || p_item_id);
        end if;

        validate_item(p_item_id);
    exception
        when others then
            rollback to sp_toggle_item;
            raise;
    end toggle_item_active;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Item (Only When No Purchases/Rules/Experts/Conditions)
    -- -------------------------------------------------------------------------
    procedure delete_item(
        p_item_id in number,
        p_emp_id  in number default null
    ) is
        l_code      df_item.item_code%type;
        l_pur_cnt   number;
        l_rule_cnt  number;
        l_exp_cnt   number;
        l_cond_cnt  number;
        l_started   boolean := false;
    begin
        savepoint sp_delete_item;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete items');
        l_started := true;

        begin
            select item_code
              into l_code
              from df_item
             where item_id = p_item_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20415, 'Item not found: ' || p_item_id);
        end;

        select (select count(*) from df_purchase where primary_item_id = p_item_id) +
               (select count(*) from df_purchase_item where item_id = p_item_id)
          into l_pur_cnt
          from dual;
        if l_pur_cnt > 0 then
            raise_application_error(-20445,
                'Cannot delete item "' || l_code || '" because ' || l_pur_cnt ||
                ' procurement transaction(s) reference it. Deactivate it instead.');
        end if;

        select count(*) into l_rule_cnt from df_approval_rule where item_id = p_item_id;
        if l_rule_cnt > 0 then
            raise_application_error(-20446,
                'Cannot delete item "' || l_code || '" because ' || l_rule_cnt ||
                ' approval policy rule(s) reference it. Delete unused policies first.');
        end if;

        select count(*)
          into l_cond_cnt
          from df_workflow_condition
         where field_name = 'ITEM_ID'
           and (value1 = to_char(p_item_id)
             or value2 = to_char(p_item_id)
             or instr(',' || replace(value1, ' ', '') || ',', ',' || to_char(p_item_id) || ',') > 0);
        if l_cond_cnt > 0 then
            raise_application_error(-20447,
                'Cannot delete item "' || l_code || '" because ' || l_cond_cnt ||
                ' workflow step condition(s) reference it.');
        end if;

        select count(*) into l_exp_cnt from df_item_expert where item_id = p_item_id;
        if l_exp_cnt > 0 then
            raise_application_error(-20448,
                'Cannot delete item "' || l_code || '" because ' || l_exp_cnt ||
                ' item expert assignment(s) exist. Delete unused expert assignments first.');
        end if;

        delete from df_item where item_id = p_item_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_delete_item;
            raise;
    end delete_item;

    -- -------------------------------------------------------------------------
    -- Atomic Save: Create or Update DF_ITEM_EXPERT
    -- -------------------------------------------------------------------------
    procedure save_item_expert_json(
        p_payload        in  clob,
        p_item_expert_id out number
    ) is
        l_root       json_object_t;
        l_ie_id      number;
        l_item_id    number;
        l_emp_raw    varchar2(60);
        l_emp_id     number;
        l_comp_id    number;
        l_comp_code  varchar2(30);
        l_unit_id    number;
        l_unit_code  varchar2(30);
        l_loc_id     number;
        l_loc_code   varchar2(30);
        l_primary_yn varchar2(1);
        l_priority   number;
        l_eff_from   date;
        l_eff_to     date;
        l_active_yn  varchar2(1);
        l_user       varchar2(255) := coalesce(
                         sys_context('APEX$SESSION', 'APP_USER'),
                         sys_context('USERENV', 'SESSION_USER'),
                         user);
    begin
        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20442, 'Empty item expert save payload.');
        end if;

        l_root := json_object_t.parse(p_payload);

        l_ie_id      := json_num(l_root, 'item_expert_id', 'Item Expert ID');
        l_item_id    := json_num(l_root, 'item_id', 'Item');
        l_emp_raw    := trim(json_str(l_root, 'emp_id'));
        if l_emp_raw is not null then
            if regexp_like(l_emp_raw, '^\d+$') then
                l_emp_id := to_number(l_emp_raw);
            else
                begin
                    select e.id into l_emp_id
                      from employees e
                     where upper(e.emp_id) = upper(l_emp_raw)
                       and nvl(e.status, 0) = 1
                       and rownum = 1;
                exception
                    when no_data_found then
                        raise_application_error(-20428,
                            'Employee "' || upper(l_emp_raw) || '" was not found as an active row in EMPLOYEES.');
                end;
            end if;
        end if;
        l_comp_id    := json_num(l_root, 'company_id', 'Company ID');
        l_comp_code  := substr(json_str(l_root, 'company_code'), 1, 30);
        l_unit_id    := json_num(l_root, 'unit_id', 'Unit ID');
        l_unit_code  := substr(json_str(l_root, 'unit_code'), 1, 30);
        l_loc_id     := json_num(l_root, 'location_id', 'Location ID');
        l_loc_code   := substr(json_str(l_root, 'location_code'), 1, 30);
        l_primary_yn := nvl(upper(json_str(l_root, 'primary_yn')), 'Y');
        l_priority   := nvl(json_num(l_root, 'priority_no', 'Priority Number'), 100);
        l_eff_from   := nvl(json_date(l_root, 'effective_from', 'Effective From'), trunc(sysdate));
        l_eff_to     := json_date(l_root, 'effective_to', 'Effective To');
        l_active_yn  := nvl(upper(json_str(l_root, 'active_yn')), 'Y');

        if l_comp_id is null then l_comp_code := null; end if;
        if l_unit_id is null then l_unit_code := null; end if;
        if l_loc_id  is null then l_loc_code  := null; end if;

        savepoint sp_save_item_expert;

        if l_ie_id is null then
            insert into df_item_expert(
                item_id, emp_id,
                company_id, company_code,
                unit_id, unit_code,
                location_id, location_code,
                primary_yn, priority_no,
                effective_from, effective_to,
                active_yn, created_by)
            values (
                l_item_id, l_emp_id,
                l_comp_id, l_comp_code,
                l_unit_id, l_unit_code,
                l_loc_id, l_loc_code,
                l_primary_yn, l_priority,
                l_eff_from, l_eff_to,
                l_active_yn, l_user)
            returning item_expert_id into l_ie_id;
        else
            update df_item_expert
               set item_id        = l_item_id,
                   emp_id         = l_emp_id,
                   company_id     = l_comp_id,
                   company_code   = l_comp_code,
                   unit_id        = l_unit_id,
                   unit_code      = l_unit_code,
                   location_id    = l_loc_id,
                   location_code  = l_loc_code,
                   primary_yn     = l_primary_yn,
                   priority_no    = l_priority,
                   effective_from = l_eff_from,
                   effective_to   = l_eff_to,
                   active_yn      = l_active_yn
             where item_expert_id = l_ie_id;

            if sql%rowcount = 0 then
                raise_application_error(-20432, 'Item expert assignment not found: ' || l_ie_id);
            end if;
        end if;

        validate_item_expert(l_ie_id);
        p_item_expert_id := l_ie_id;
    exception
        when others then
            rollback to sp_save_item_expert;
            raise;
    end save_item_expert_json;

    -- -------------------------------------------------------------------------
    -- Toggle Item Expert Active Status (Re-validates conflicts on Activation)
    -- -------------------------------------------------------------------------
    procedure toggle_item_expert_active(
        p_item_expert_id in number,
        p_target_yn      in varchar2
    ) is
        l_target varchar2(1) := upper(trim(p_target_yn));
    begin
        if l_target not in ('Y', 'N') then
            raise_application_error(-20427, 'Target active status must be Y or N.');
        end if;

        savepoint sp_toggle_item_expert;

        update df_item_expert
           set active_yn = l_target
         where item_expert_id = p_item_expert_id;

        if sql%rowcount = 0 then
            raise_application_error(-20432, 'Item expert assignment not found: ' || p_item_expert_id);
        end if;

        validate_item_expert(p_item_expert_id);
    exception
        when others then
            rollback to sp_toggle_item_expert;
            raise;
    end toggle_item_expert_active;

    -- -------------------------------------------------------------------------
    -- Promote a Backup Expert to Primary (Atomically demotes conflicting
    -- active Primary expert in the exact same scope and priority window)
    -- -------------------------------------------------------------------------
    procedure promote_expert_primary(
        p_item_expert_id in number
    ) is
        l_ie df_item_expert%rowtype;
    begin
        savepoint sp_promote_expert;

        begin
            select *
              into l_ie
              from df_item_expert
             where item_expert_id = p_item_expert_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20432, 'Item expert assignment not found: ' || p_item_expert_id);
        end;

        -- Demote any active primary expert that shares the exact same item, scope, priority, and overlapping dates
        for dup in (
            select x.item_expert_id, x.priority_no
              from df_item_expert x
             where x.item_expert_id <> l_ie.item_expert_id
               and x.item_id = l_ie.item_id
               and x.active_yn = 'Y'
               and x.primary_yn = 'Y'
               and x.priority_no = l_ie.priority_no
               and nvl(x.company_id, -1)  = nvl(l_ie.company_id, -1)
               and nvl(x.unit_id, -1)     = nvl(l_ie.unit_id, -1)
               and nvl(x.location_id, -1) = nvl(l_ie.location_id, -1)
               and nvl(x.effective_to, date '2999-12-31') >= l_ie.effective_from
               and nvl(l_ie.effective_to, date '2999-12-31') >= x.effective_from
        ) loop
            declare
                l_next_prio number;
            begin
                select greatest(dup.priority_no, nvl(max(b.priority_no), dup.priority_no - 10)) + 10
                  into l_next_prio
                  from df_item_expert b
                 where b.item_id = l_ie.item_id
                   and b.active_yn = 'Y'
                   and b.primary_yn = 'N'
                   and nvl(b.company_id, -1)  = nvl(l_ie.company_id, -1)
                   and nvl(b.unit_id, -1)     = nvl(l_ie.unit_id, -1)
                   and nvl(b.location_id, -1) = nvl(l_ie.location_id, -1);

                update df_item_expert
                   set primary_yn  = 'N',
                       priority_no = l_next_prio
                 where item_expert_id = dup.item_expert_id;
            end;
        end loop;

        update df_item_expert
           set primary_yn = 'Y'
         where item_expert_id = l_ie.item_expert_id;

        validate_item_expert(l_ie.item_expert_id);
    exception
        when others then
            rollback to sp_promote_expert;
            raise;
    end promote_expert_primary;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Item Expert (Only When No Route Transactions Used It)
    -- -------------------------------------------------------------------------
    procedure delete_item_expert(
        p_item_expert_id in number,
        p_emp_id         in number default null
    ) is
        l_ie      df_item_expert%rowtype;
        l_tx_cnt  number;
        l_started boolean := false;
    begin
        savepoint sp_delete_item_expert;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete item expert assignments');
        l_started := true;

        begin
            select *
              into l_ie
              from df_item_expert
             where item_expert_id = p_item_expert_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20432, 'Item expert assignment not found: ' || p_item_expert_id);
        end;

        select count(*)
          into l_tx_cnt
          from df_document_route dr
          join df_document d on d.document_id = dr.document_id
          join df_purchase p on p.document_id = d.document_id
         where p.primary_item_id = l_ie.item_id
           and (dr.assigned_emp_id = l_ie.emp_id or dr.delegated_from_emp_id = l_ie.emp_id)
           and (l_ie.company_id is null or l_ie.company_id = d.company_id)
           and (l_ie.unit_id is null or l_ie.unit_id = d.unit_id)
           and (l_ie.location_id is null or l_ie.location_id = d.location_id);

        if l_tx_cnt > 0 then
            raise_application_error(-20449,
                'Cannot delete item expert assignment because ' || l_tx_cnt ||
                ' document route transaction(s) have already used this expert for this item. Deactivate or end-date it instead.');
        end if;

        delete from df_item_expert where item_expert_id = p_item_expert_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_delete_item_expert;
            raise;
    end delete_item_expert;

end pkg_df_item_expert_api;
/

-- =============================================================================
-- BEGIN: 19_document_type_api.sql
-- =============================================================================
-- =============================================================================
-- Document Types and Number Formats Master Setup API (Oracle 19c / APEX 21.2 - Page 101)
-- Objects created:
--   1. V_DF_DOCUMENT_TYPE_ADMIN  (document type master view with usage, workflow, format metrics)
--   2. V_DF_NUMBER_FORMAT_ADMIN  (number format and scoped counter view with scope and next-serial info)
--   3. PKG_DF_DOCUMENT_TYPE_API  (pure DB validation, JSON providers, preview, atomic DML)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - UI markup lives in apex_page_101_document_types/p101_document_types_html.sql.
--   - AJAX callbacks live in apex_page_101_document_types/p101_document_types_ajax.sql.
--   - Styles live in apex_page_101_document_types/p101_document_types.css.
--   - Client JS lives in apex_page_101_document_types/p101_document_types_global.js
--     and apex_page_101_document_types/p101_document_types_init.js.
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace view v_df_document_type_admin as
select dt.type_id,
       dt.type_code,
       dt.type_name,
       dt.description,
       dt.is_purchase_yn,
       dt.allow_review_yn,
       dt.allow_return_yn,
       dt.allow_distribution_yn,
       dt.number_prefix,
       dt.active_yn,
       (select count(*)
          from df_workflow w
         where w.type_id = dt.type_id) workflow_count,
       (select count(*)
          from df_workflow w
         where w.type_id = dt.type_id
           and w.active_yn = 'Y'
           and trunc(sysdate) between w.effective_from and nvl(w.effective_to, date '2999-12-31')) active_workflow_count,
       (select count(*)
          from df_document d
         where d.type_id = dt.type_id) document_count,
       (select count(*)
          from df_number_format nf
         where nf.type_id = dt.type_id) total_format_count,
       (select count(*)
          from df_number_format nf
         where nf.type_id = dt.type_id
           and nf.active_yn = 'Y') active_format_count,
       (select count(*)
          from df_number_format nf
         where nf.type_id = dt.type_id
           and (nf.company_id is not null or nf.location_id is not null)) scoped_format_count,
       case
           when exists (
               select 1
                 from df_number_format nf
                where nf.type_id = dt.type_id
                  and nf.company_id is null
                  and nf.location_id is null
                  and nf.active_yn = 'Y'
           ) then 'Y'
           else 'N'
       end has_global_template_yn,
       (select nf.format_mask
          from df_number_format nf
         where nf.type_id = dt.type_id
           and nf.active_yn = 'Y'
         order by case when nf.company_id is null and nf.location_id is null then 0 else 1 end,
                  nf.number_format_id
         fetch first 1 row only) default_format_mask,
       (select nf.reset_type
          from df_number_format nf
         where nf.type_id = dt.type_id
           and nf.active_yn = 'Y'
         order by case when nf.company_id is null and nf.location_id is null then 0 else 1 end,
                  nf.number_format_id
         fetch first 1 row only) default_reset_type,
       (select nf.sequence_width
          from df_number_format nf
         where nf.type_id = dt.type_id
           and nf.active_yn = 'Y'
         order by case when nf.company_id is null and nf.location_id is null then 0 else 1 end,
                  nf.number_format_id
         fetch first 1 row only) default_seq_width,
       case
           when dt.active_yn = 'N' then 'INACTIVE'
           when not exists (
               select 1
                 from df_number_format nf
                where nf.type_id = dt.type_id
                  and nf.active_yn = 'Y'
           ) then 'MISSING_FORMAT'
           when not exists (
               select 1
                 from df_workflow w
                where w.type_id = dt.type_id
                  and w.active_yn = 'Y'
                  and trunc(sysdate) between w.effective_from and nvl(w.effective_to, date '2999-12-31')
           ) then 'MISSING_WORKFLOW'
           else 'READY'
       end readiness_status,
       case
           when exists (select 1 from df_document d where d.type_id = dt.type_id)
             or exists (select 1 from df_workflow w where w.type_id = dt.type_id)
             or exists (select 1 from df_number_format nf
                         where nf.type_id = dt.type_id
                           and (nvl(nf.last_number, 0) > 0 or nf.last_period is not null))
           then 'N'
           else 'Y'
       end can_delete_yn,
       dt.created_by,
       dt.created_at
  from df_document_type dt;

create or replace view v_df_number_format_admin as
select nf.number_format_id,
       nf.type_id,
       dt.type_code,
       dt.type_name,
       dt.active_yn type_active_yn,
       nf.company_id,
       coalesce(nf.company_code, trim(co.code)) company_code,
       trim(co.name) company_name,
       nf.location_id,
       coalesce(nf.location_code, trim(loc.code)) location_code,
       trim(loc.name) location_name,
       nf.prefix,
       nf.reset_type,
       nf.format_mask,
       nf.sequence_width,
       nf.last_period,
       nf.last_number,
       nf.active_yn,
       (case when nf.company_id is not null then 1 else 0 end +
        case when nf.location_id is not null then 1 else 0 end) scope_specificity,
       case
           when nf.company_id is null and nf.location_id is null then 'GLOBAL_TEMPLATE'
           when nf.company_id is not null and nf.location_id is null then 'COMPANY_TEMPLATE'
           when nf.company_id is null and nf.location_id is not null then 'LOCATION_TEMPLATE'
           else 'SCOPED_COUNTER'
       end scope_kind,
       case
           when nf.company_id is null and nf.location_id is null
           then 'Global Default Template (All Companies / Locations)'
           else ltrim(
               case when nf.company_id is not null
                    then ' / Co:' || coalesce(trim(co.code), nf.company_code, trim(co.name), to_char(nf.company_id)) end ||
               case when nf.location_id is not null
                    then ' / Loc:' || coalesce(trim(loc.name), trim(loc.code), nf.location_code, to_char(nf.location_id)) end,
               ' /')
       end scope_summary,
       case nf.reset_type
           when 'MONTHLY' then to_char(sysdate, 'YYYYMM')
           when 'YEARLY'  then to_char(sysdate, 'YYYY')
           else 'ALL'
       end current_period,
       case
           when nf.last_period is null
             or nf.last_period <> (case nf.reset_type
                                       when 'MONTHLY' then to_char(sysdate, 'YYYYMM')
                                       when 'YEARLY'  then to_char(sysdate, 'YYYY')
                                       else 'ALL'
                                   end)
           then 1
           else nvl(nf.last_number, 0) + 1
       end next_seq_number,
       case
           when nvl(nf.last_number, 0) > 0 or nf.last_period is not null then 'N'
           else 'Y'
       end can_delete_yn
  from df_number_format nf
  join df_document_type dt on dt.type_id = nf.type_id
  left join company co on co.id = nf.company_id
  left join branch_depo loc on loc.id = nf.location_id;

create or replace package pkg_df_document_type_api authid definer as
    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN
    procedure emit_clob(p_clob in clob);

    -- Mirrors PKG_DF_DOCUMENT.GENERATE_DOCUMENT_NO formatting without incrementing serials
    function preview_number(
        p_prefix         in varchar2,
        p_format_mask    in varchar2,
        p_reset_type     in varchar2 default 'MONTHLY',
        p_sequence_width in number   default 5,
        p_company_id     in number   default null,
        p_location_id    in number   default null,
        p_company_code   in varchar2 default null,
        p_location_code  in varchar2 default null,
        p_next_seq       in number   default 1,
        p_as_of_date     in date     default sysdate
    ) return varchar2;

    -- Server-side validations
    procedure validate_document_type(p_type_id in number);
    procedure validate_number_format(p_number_format_id in number);

    -- Page 101 initial bootstrap JSON (KPIs, doc types, number formats, org LOVs, URLs)
    function get_page_bootstrap_json return clob;

    -- JSON writer for APEX Ajax Callbacks
    procedure write_dashboard_data_json;

    -- Transactional Document Type operations
    procedure save_document_type_json(
        p_payload in  clob,
        p_type_id out number
    );

    procedure toggle_document_type_active(
        p_type_id   in number,
        p_target_yn in varchar2
    );

    procedure delete_document_type(
        p_type_id in number,
        p_emp_id  in number default null
    );

    -- Transactional Number Format operations
    procedure save_number_format_json(
        p_payload          in  clob,
        p_number_format_id out number
    );

    procedure toggle_number_format_active(
        p_number_format_id in number,
        p_target_yn        in varchar2
    );

    procedure delete_number_format(
        p_number_format_id in number,
        p_emp_id           in number default null
    );

    -- One-click creation of missing Global Default Template for a document type
    procedure provision_default_format(
        p_type_id          in  number,
        p_number_format_id out number
    );
end pkg_df_document_type_api;
/

create or replace package body pkg_df_document_type_api as

    -- -------------------------------------------------------------------------
    -- Internal JSON parsing helpers (Oracle 19c JSON_OBJECT_T)
    -- -------------------------------------------------------------------------
    function json_str(p_obj in json_object_t, p_key in varchar2) return varchar2 is
        l_elem json_element_t;
    begin
        if not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_string then
            return trim(p_obj.get_string(p_key));
        end if;
        return trim(l_elem.to_string);
    end json_str;

    function json_num(
        p_obj        in json_object_t,
        p_key        in varchar2,
        p_field_name in varchar2
    ) return number is
        l_elem json_element_t;
        l_raw  varchar2(200);
    begin
        if not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_number then
            return p_obj.get_number(p_key);
        end if;
        l_raw := trim(replace(p_obj.get_string(p_key), ',', ''));
        if l_raw is null then
            return null;
        end if;
        return to_number(l_raw, '999999999999999999999999D9999999999', 'NLS_NUMERIC_CHARACTERS=''.,''');
    exception
        when value_error then
            begin
                return to_number(l_raw);
            exception
                when value_error then
                    raise_application_error(-20501, p_field_name || ' must be a valid number.');
            end;
    end json_num;

    -- -------------------------------------------------------------------------
    -- Safe CLOB streaming helper
    -- -------------------------------------------------------------------------
    procedure emit_clob(p_clob in clob) is
        l_len    pls_integer := nvl(dbms_lob.getlength(p_clob), 0);
        l_offset pls_integer := 1;
        l_chunk  pls_integer := 8000;
    begin
        while l_offset <= l_len loop
            sys.htp.prn(dbms_lob.substr(p_clob, l_chunk, l_offset));
            l_offset := l_offset + l_chunk;
        end loop;
    end emit_clob;

    -- -------------------------------------------------------------------------
    -- Document Number Formatter (mirrors PKG_DF_DOCUMENT.GENERATE_DOCUMENT_NO)
    -- -------------------------------------------------------------------------
    function preview_number(
        p_prefix         in varchar2,
        p_format_mask    in varchar2,
        p_reset_type     in varchar2 default 'MONTHLY',
        p_sequence_width in number   default 5,
        p_company_id     in number   default null,
        p_location_id    in number   default null,
        p_company_code   in varchar2 default null,
        p_location_code  in varchar2 default null,
        p_next_seq       in number   default 1,
        p_as_of_date     in date     default sysdate
    ) return varchar2 is
        l_mask       varchar2(200) := nvl(trim(p_format_mask), '{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}');
        l_prefix     varchar2(40)  := upper(nvl(trim(p_prefix), 'DOC'));
        l_width      number        := least(greatest(trunc(nvl(p_sequence_width, 5)), 1), 12);
        l_seq        number        := greatest(trunc(nvl(p_next_seq, 1)), 1);
        l_dt         date          := nvl(p_as_of_date, sysdate);
        l_comp_token varchar2(40);
        l_loc_token  varchar2(40);
        l_result     varchar2(200);
    begin
        l_comp_token := coalesce(
            upper(trim(p_company_code)),
            case when p_company_id is not null then 'C' || to_char(p_company_id) end
        );
        l_loc_token := coalesce(
            upper(trim(p_location_code)),
            case when p_location_id is not null then 'L' || to_char(p_location_id) end
        );

        l_result := replace(l_mask, '{PREFIX}', l_prefix);
        l_result := replace(l_result, '{COMP}', nvl(l_comp_token, ''));
        l_result := replace(l_result, '{LOC}', nvl(l_loc_token, ''));
        l_result := replace(l_result, '{YYYYMM}', to_char(l_dt, 'YYYYMM'));
        l_result := replace(l_result, '{YYYY}', to_char(l_dt, 'YYYY'));
        l_result := replace(l_result, '{SEQ}', lpad(l_seq, l_width, '0'));
        l_result := regexp_replace(l_result, '-{2,}', '-');
        l_result := trim(both '-' from l_result);
        return l_result;
    end preview_number;

    -- -------------------------------------------------------------------------
    -- Server-side Document Type Validation
    -- -------------------------------------------------------------------------
    procedure validate_document_type(p_type_id in number) is
        l_dt  df_document_type%rowtype;
        l_dup number;
    begin
        select *
          into l_dt
          from df_document_type
         where type_id = p_type_id;

        if trim(l_dt.type_code) is null then
            raise_application_error(-20510, 'Document Type Code is required.');
        end if;

        if not regexp_like(l_dt.type_code, '^[A-Z0-9][A-Z0-9_-]{1,19}$') then
            raise_application_error(-20511,
                'Type Code must be 2-20 characters using uppercase letters, digits, underscore (_), or hyphen (-).');
        end if;

        if trim(l_dt.type_name) is null then
            raise_application_error(-20512, 'Document Type Name is required.');
        end if;

        if trim(l_dt.number_prefix) is null then
            raise_application_error(-20513, 'Default Number Prefix is required.');
        end if;

        if not regexp_like(l_dt.number_prefix, '^[A-Z0-9][A-Z0-9_-]{0,19}$') then
            raise_application_error(-20514,
                'Number Prefix must be 1-20 characters using uppercase letters, digits, underscore (_), or hyphen (-).');
        end if;

        if l_dt.is_purchase_yn not in ('Y', 'N')
           or l_dt.allow_review_yn not in ('Y', 'N')
           or l_dt.allow_return_yn not in ('Y', 'N')
           or l_dt.allow_distribution_yn not in ('Y', 'N')
           or l_dt.active_yn not in ('Y', 'N') then
            raise_application_error(-20515, 'All Document Type feature flags must be Y or N.');
        end if;

        select count(*)
          into l_dup
          from df_document_type x
         where x.type_id <> l_dt.type_id
           and upper(x.type_code) = upper(l_dt.type_code);

        if l_dup > 0 then
            raise_application_error(-20518,
                'Another document type already uses Type Code "' || l_dt.type_code || '".');
        end if;
    exception
        when no_data_found then
            raise_application_error(-20519, 'Document Type not found: ' || p_type_id);
    end validate_document_type;

    -- -------------------------------------------------------------------------
    -- Server-side Number Format Validation
    -- -------------------------------------------------------------------------
    procedure validate_number_format(p_number_format_id in number) is
        l_nf       df_number_format%rowtype;
        l_type_cnt number;
        l_dup_cnt  number;
    begin
        select *
          into l_nf
          from df_number_format
         where number_format_id = p_number_format_id;

        if l_nf.type_id is null then
            raise_application_error(-20520, 'Document Type is required for a number format.');
        end if;

        select count(*)
          into l_type_cnt
          from df_document_type
         where type_id = l_nf.type_id;

        if l_type_cnt = 0 then
            raise_application_error(-20521, 'Selected Document Type does not exist.');
        end if;

        if trim(l_nf.prefix) is null then
            raise_application_error(-20522, 'Number Prefix is required.');
        end if;

        if not regexp_like(l_nf.prefix, '^[A-Z0-9][A-Z0-9_-]{0,19}$') then
            raise_application_error(-20523,
                'Prefix must be 1-20 characters using uppercase letters, digits, underscore (_), or hyphen (-).');
        end if;

        if l_nf.reset_type not in ('MONTHLY', 'YEARLY', 'NEVER') then
            raise_application_error(-20524, 'Reset Cycle must be MONTHLY, YEARLY, or NEVER.');
        end if;

        if trim(l_nf.format_mask) is null or length(trim(l_nf.format_mask)) > 100 then
            raise_application_error(-20525, 'Format Mask is required and must be 100 characters or fewer.');
        end if;

        if instr(l_nf.format_mask, '{SEQ}') = 0 then
            raise_application_error(-20526,
                'Format Mask must include the {SEQ} token so every submitted document gets a unique serial number.');
        end if;

        if (l_nf.company_id is not null or l_nf.location_id is not null)
           and instr(l_nf.format_mask, '{COMP}') = 0
           and instr(l_nf.format_mask, '{LOC}') = 0 then
            raise_application_error(-20527,
                'Scoped Company or Location formats must include {COMP} or {LOC} in the Format Mask to prevent document number collisions.');
        end if;

        if l_nf.sequence_width is null
           or l_nf.sequence_width < 1
           or l_nf.sequence_width > 12
           or l_nf.sequence_width <> trunc(l_nf.sequence_width) then
            raise_application_error(-20528, 'Sequence Width must be a whole number between 1 and 12.');
        end if;

        if l_nf.active_yn not in ('Y', 'N') then
            raise_application_error(-20529, 'Active flag must be Y or N.');
        end if;

        -- Guard against duplicate scope (matches DF_NUMBER_FORMAT_U_SCOPE)
        select count(*)
          into l_dup_cnt
          from df_number_format x
         where x.number_format_id <> l_nf.number_format_id
           and x.type_id = l_nf.type_id
           and nvl(x.company_id, -1) = nvl(l_nf.company_id, -1)
           and nvl(x.location_id, -1) = nvl(l_nf.location_id, -1);

        if l_dup_cnt > 0 then
            raise_application_error(-20530,
                'A number format already exists for this Document Type, Company, and Location scope. Edit the existing format instead.');
        end if;
    exception
        when no_data_found then
            raise_application_error(-20531, 'Number Format not found: ' || p_number_format_id);
    end validate_number_format;

    -- -------------------------------------------------------------------------
    -- Internal JSON writer for KPIs, Document Types, and Number Formats
    -- -------------------------------------------------------------------------
    procedure write_dashboard_data_json is
        l_total_types      number := 0;
        l_active_types     number := 0;
        l_purchase_types   number := 0;
        l_missing_setup    number := 0;
        l_total_documents  number := 0;
        l_total_formats    number := 0;
        l_active_formats   number := 0;
        l_scoped_counters  number := 0;
        l_sample_no        varchar2(200);
    begin
        select count(*),
               count(case when active_yn = 'Y' then 1 end),
               count(case when active_yn = 'Y' and is_purchase_yn = 'Y' then 1 end),
               count(case when active_yn = 'Y' and readiness_status <> 'READY' then 1 end),
               nvl(sum(document_count), 0)
          into l_total_types, l_active_types, l_purchase_types, l_missing_setup, l_total_documents
          from v_df_document_type_admin;

        select count(*),
               count(case when active_yn = 'Y' then 1 end),
               count(case when company_id is not null or location_id is not null then 1 end)
          into l_total_formats, l_active_formats, l_scoped_counters
          from v_df_number_format_admin;

        apex_json.write('is_super_admin', pkg_df_security.is_super_admin = 'Y');

        apex_json.open_object('kpis');
        apex_json.write('total_types',     l_total_types);
        apex_json.write('active_types',    l_active_types);
        apex_json.write('purchase_types',  l_purchase_types);
        apex_json.write('missing_setup',   l_missing_setup);
        apex_json.write('total_documents', l_total_documents);
        apex_json.write('total_formats',   l_total_formats);
        apex_json.write('active_formats',  l_active_formats);
        apex_json.write('scoped_counters', l_scoped_counters);
        apex_json.close_object;

        -- Document Types list
        apex_json.open_array('doc_types');
        for dt in (
            select *
              from v_df_document_type_admin
             order by case when active_yn = 'Y' then 0 else 1 end,
                      case when is_purchase_yn = 'Y' then 0 else 1 end,
                      upper(type_name),
                      type_id
        ) loop
            l_sample_no := preview_number(
                p_prefix         => dt.number_prefix,
                p_format_mask    => nvl(dt.default_format_mask, '{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}'),
                p_reset_type     => nvl(dt.default_reset_type, 'MONTHLY'),
                p_sequence_width => nvl(dt.default_seq_width, 5),
                p_company_code   => 'COMP',
                p_location_code  => 'LOC',
                p_next_seq       => 1
            );

            apex_json.open_object;
            apex_json.write('type_id',                dt.type_id);
            apex_json.write('type_code',              dt.type_code);
            apex_json.write('type_name',              dt.type_name);
            apex_json.write('description',            dt.description);
            apex_json.write('is_purchase_yn',         dt.is_purchase_yn);
            apex_json.write('allow_review_yn',        dt.allow_review_yn);
            apex_json.write('allow_return_yn',        dt.allow_return_yn);
            apex_json.write('allow_distribution_yn',  dt.allow_distribution_yn);
            apex_json.write('number_prefix',          dt.number_prefix);
            apex_json.write('active_yn',              dt.active_yn);
            apex_json.write('workflow_count',         dt.workflow_count);
            apex_json.write('active_workflow_count',  dt.active_workflow_count);
            apex_json.write('document_count',         dt.document_count);
            apex_json.write('total_format_count',     dt.total_format_count);
            apex_json.write('active_format_count',    dt.active_format_count);
            apex_json.write('scoped_format_count',    dt.scoped_format_count);
            apex_json.write('has_global_template_yn', dt.has_global_template_yn);
            apex_json.write('default_format_mask',    dt.default_format_mask);
            apex_json.write('default_reset_type',     dt.default_reset_type);
            apex_json.write('default_seq_width',      dt.default_seq_width);
            apex_json.write('sample_number',          l_sample_no);
            apex_json.write('readiness_status',       dt.readiness_status);
            apex_json.write('can_delete_yn',          dt.can_delete_yn);
            apex_json.write('created_by',             dt.created_by);
            apex_json.write('created_at',             to_char(dt.created_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Number Formats list (Global Default Templates first, then Company/Location counters)
        apex_json.open_array('number_formats');
        for nf in (
            select *
              from v_df_number_format_admin
             order by type_id,
                      scope_specificity asc,
                      case when active_yn = 'Y' then 0 else 1 end,
                      upper(nvl(company_code, ' ')),
                      upper(nvl(location_code, ' ')),
                      number_format_id
        ) loop
            l_sample_no := preview_number(
                p_prefix         => nf.prefix,
                p_format_mask    => nf.format_mask,
                p_reset_type     => nf.reset_type,
                p_sequence_width => nf.sequence_width,
                p_company_id     => nf.company_id,
                p_location_id    => nf.location_id,
                p_company_code   => nvl(nf.company_code, case when nf.company_id is null then 'COMP' end),
                p_location_code  => nvl(nf.location_code, case when nf.location_id is null then 'LOC' end),
                p_next_seq       => nf.next_seq_number
            );

            apex_json.open_object;
            apex_json.write('number_format_id',  nf.number_format_id);
            apex_json.write('type_id',           nf.type_id);
            apex_json.write('type_code',         nf.type_code);
            apex_json.write('type_name',         nf.type_name);
            apex_json.write('type_active_yn',    nf.type_active_yn);
            apex_json.write('company_id',        nf.company_id);
            apex_json.write('company_code',      nf.company_code);
            apex_json.write('company_name',      nf.company_name);
            apex_json.write('location_id',       nf.location_id);
            apex_json.write('location_code',     nf.location_code);
            apex_json.write('location_name',     nf.location_name);
            apex_json.write('prefix',            nf.prefix);
            apex_json.write('reset_type',        nf.reset_type);
            apex_json.write('format_mask',       nf.format_mask);
            apex_json.write('sequence_width',    nf.sequence_width);
            apex_json.write('last_period',       nf.last_period);
            apex_json.write('last_number',       nf.last_number);
            apex_json.write('active_yn',         nf.active_yn);
            apex_json.write('scope_specificity', nf.scope_specificity);
            apex_json.write('scope_kind',        nf.scope_kind);
            apex_json.write('scope_summary',     nf.scope_summary);
            apex_json.write('current_period',    nf.current_period);
            apex_json.write('next_seq_number',   nf.next_seq_number);
            apex_json.write('sample_next_no',    l_sample_no);
            apex_json.write('can_delete_yn',     nf.can_delete_yn);
            apex_json.close_object;
        end loop;
        apex_json.close_array;
    end write_dashboard_data_json;

    -- -------------------------------------------------------------------------
    -- Page 101 Bootstrap JSON Provider (HRMS COMPANY + BRANCH_DEPO LOVs)
    -- -------------------------------------------------------------------------
    function get_page_bootstrap_json return clob is
        l_json_clob clob;
    begin
        apex_json.initialize_clob_output;
        apex_json.open_object;
        apex_json.write('today',       to_char(trunc(sysdate), 'YYYY-MM-DD'));
        apex_json.write('page103_url', apex_page.get_url(p_page => 103));
        apex_json.write('page106_url', apex_page.get_url(p_page => 106));
        apex_json.write('page109_url', apex_page.get_url(p_page => 109));
        apex_json.write('page113_url', apex_page.get_url(p_page => 113));

        write_dashboard_data_json;

        -- Organization LOVs sourced directly from HR master tables
        apex_json.open_array('companies');
        for c in (
            select company_id, company_code, company_name, display_label
              from v_df_company
             order by display_label, company_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    c.company_id);
            apex_json.write('code',  nvl(c.company_code, upper(substr(c.company_name, 1, 10))));
            apex_json.write('label', c.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('locations');
        for l in (
            select branch_depo_id, branch_code, branch_name, is_depo, display_label
              from v_df_branch_depo
             order by is_depo, display_label, branch_depo_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    l.branch_depo_id);
            apex_json.write('code',  nvl(l.branch_code, upper(substr(l.branch_name, 1, 10))));
            apex_json.write('label', l.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.close_object;
        l_json_clob := apex_json.get_clob_output;
        apex_json.free_output;
        return l_json_clob;
    exception
        when others then
            apex_json.free_output;
            raise;
    end get_page_bootstrap_json;

    -- -------------------------------------------------------------------------
    -- Transactional Save: Document Type (+ optional auto-provisioned default format)
    -- -------------------------------------------------------------------------
    procedure save_document_type_json(
        p_payload in  clob,
        p_type_id out number
    ) is
        l_obj            json_object_t;
        l_type_id        number;
        l_type_code      varchar2(20);
        l_type_name      varchar2(120);
        l_description    varchar2(1000);
        l_is_purchase    varchar2(1);
        l_allow_review   varchar2(1);
        l_allow_return   varchar2(1);
        l_allow_dist     varchar2(1);
        l_number_prefix  varchar2(20);
        l_active_yn      varchar2(1);
        l_auto_fmt       varchar2(1);
        l_sync_prefix    varchar2(1);
        l_fmt_mask       varchar2(100);
        l_fmt_reset      varchar2(10);
        l_fmt_width      number;
        l_existing_code  df_document_type.type_code%type;
        l_existing_pur   df_document_type.is_purchase_yn%type;
        l_doc_count      number := 0;
        l_global_fmt_id  number;
        l_global_last_no number;
        l_new_fmt_id     number;
        l_actor          varchar2(255) := coalesce(
            sys_context('APEX$SESSION', 'APP_USER'),
            sys_context('USERENV', 'SESSION_USER')
        );
    begin
        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20503, 'Empty document type payload.');
        end if;

        l_obj := json_object_t.parse(p_payload);

        l_type_id       := json_num(l_obj, 'type_id', 'Type ID');
        l_type_code     := upper(json_str(l_obj, 'type_code'));
        l_type_name     := json_str(l_obj, 'type_name');
        l_description   := substr(json_str(l_obj, 'description'), 1, 1000);
        l_is_purchase   := nvl(upper(json_str(l_obj, 'is_purchase_yn')), 'N');
        l_allow_review  := nvl(upper(json_str(l_obj, 'allow_review_yn')), 'Y');
        l_allow_return  := nvl(upper(json_str(l_obj, 'allow_return_yn')), 'Y');
        l_allow_dist    := nvl(upper(json_str(l_obj, 'allow_distribution_yn')), 'Y');
        l_number_prefix := upper(nvl(json_str(l_obj, 'number_prefix'), l_type_code));
        l_active_yn     := nvl(upper(json_str(l_obj, 'active_yn')), 'Y');
        l_auto_fmt      := nvl(upper(json_str(l_obj, 'auto_create_format')), 'Y');
        l_sync_prefix   := nvl(upper(json_str(l_obj, 'sync_global_prefix')), 'N');
        l_fmt_mask      := nvl(json_str(l_obj, 'default_format_mask'), '{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}');
        l_fmt_reset     := nvl(upper(json_str(l_obj, 'default_reset_type')), 'MONTHLY');
        l_fmt_width     := nvl(json_num(l_obj, 'default_seq_width', 'Sequence Width'), 5);

        savepoint sp_df_save_doc_type;

        if l_type_id is null then
            insert into df_document_type (
                type_code,
                type_name,
                description,
                is_purchase_yn,
                allow_review_yn,
                allow_return_yn,
                allow_distribution_yn,
                number_prefix,
                active_yn,
                created_by
            ) values (
                l_type_code,
                l_type_name,
                l_description,
                l_is_purchase,
                l_allow_review,
                l_allow_return,
                l_allow_dist,
                l_number_prefix,
                l_active_yn,
                l_actor
            ) returning type_id into l_type_id;

            validate_document_type(l_type_id);

            -- Auto-provision default global DF_NUMBER_FORMAT template so submissions work immediately
            if l_auto_fmt = 'Y' then
                insert into df_number_format (
                    type_id,
                    company_id,
                    company_code,
                    location_id,
                    location_code,
                    prefix,
                    reset_type,
                    format_mask,
                    sequence_width,
                    last_period,
                    last_number,
                    active_yn
                ) values (
                    l_type_id,
                    null,
                    null,
                    null,
                    null,
                    l_number_prefix,
                    l_fmt_reset,
                    l_fmt_mask,
                    l_fmt_width,
                    null,
                    0,
                    'Y'
                ) returning number_format_id into l_new_fmt_id;

                validate_number_format(l_new_fmt_id);
            end if;
        else
            begin
                select type_code, is_purchase_yn
                  into l_existing_code, l_existing_pur
                  from df_document_type
                 where type_id = l_type_id
                   for update;
            exception
                when no_data_found then
                    raise_application_error(-20519, 'Document Type not found: ' || l_type_id);
            end;

            -- Protect TYPE_CODE and IS_PURCHASE_YN once documents reference this type
            select count(*)
              into l_doc_count
              from df_document
             where type_id = l_type_id;

            if l_doc_count > 0 then
                if upper(nvl(l_type_code, '~')) <> upper(l_existing_code) then
                    raise_application_error(-20516,
                        'Type Code "' || l_existing_code || '" is locked because ' ||
                        l_doc_count || ' document(s) already exist for this type.');
                end if;
                if upper(nvl(l_is_purchase, '~')) <> upper(l_existing_pur) then
                    raise_application_error(-20517,
                        'Procurement Mode cannot be changed once ' ||
                        l_doc_count || ' document(s) already exist for this type.');
                end if;
            end if;

            update df_document_type
               set type_code             = l_type_code,
                   type_name             = l_type_name,
                   description           = l_description,
                   is_purchase_yn        = l_is_purchase,
                   allow_review_yn       = l_allow_review,
                   allow_return_yn       = l_allow_return,
                   allow_distribution_yn = l_allow_dist,
                   number_prefix         = l_number_prefix,
                   active_yn             = l_active_yn
             where type_id = l_type_id;

            validate_document_type(l_type_id);

            -- Optionally sync unused global template prefix if requested
            if l_sync_prefix = 'Y' then
                begin
                    select number_format_id, nvl(last_number, 0)
                      into l_global_fmt_id, l_global_last_no
                      from df_number_format
                     where type_id = l_type_id
                       and company_id is null
                       and location_id is null
                       for update;

                    if l_global_last_no = 0 then
                        update df_number_format
                           set prefix = l_number_prefix
                         where number_format_id = l_global_fmt_id;
                        validate_number_format(l_global_fmt_id);
                    end if;
                exception
                    when no_data_found then
                        null;
                end;
            end if;
        end if;

        p_type_id := l_type_id;
    exception
        when others then
            rollback to sp_df_save_doc_type;
            raise;
    end save_document_type_json;

    -- -------------------------------------------------------------------------
    -- Activate / Deactivate Document Type
    -- -------------------------------------------------------------------------
    procedure toggle_document_type_active(
        p_type_id   in number,
        p_target_yn in varchar2
    ) is
        l_target varchar2(1) := upper(trim(p_target_yn));
    begin
        if l_target not in ('Y', 'N') then
            raise_application_error(-20515, 'Target Active flag must be Y or N.');
        end if;

        savepoint sp_df_toggle_doc_type;

        update df_document_type
           set active_yn = l_target
         where type_id = p_type_id;

        if sql%rowcount = 0 then
            raise_application_error(-20519, 'Document Type not found: ' || p_type_id);
        end if;

        validate_document_type(p_type_id);
    exception
        when others then
            rollback to sp_df_toggle_doc_type;
            raise;
    end toggle_document_type_active;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Document Type (Only When No Docs/Workflows/Issued Serials)
    -- -------------------------------------------------------------------------
    procedure delete_document_type(
        p_type_id in number,
        p_emp_id  in number default null
    ) is
        l_code        df_document_type.type_code%type;
        l_doc_cnt     number;
        l_wf_cnt      number;
        l_used_nf_cnt number;
        l_started     boolean := false;
    begin
        savepoint sp_df_del_doc_type;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete document types');
        l_started := true;

        begin
            select type_code
              into l_code
              from df_document_type
             where type_id = p_type_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20519, 'Document Type not found: ' || p_type_id);
        end;

        select count(*) into l_doc_cnt from df_document where type_id = p_type_id;
        if l_doc_cnt > 0 then
            raise_application_error(-20535,
                'Cannot delete Document Type "' || l_code || '" because ' || l_doc_cnt ||
                ' document transaction(s) exist. Deactivate it instead.');
        end if;

        select count(*) into l_wf_cnt from df_workflow where type_id = p_type_id;
        if l_wf_cnt > 0 then
            raise_application_error(-20536,
                'Cannot delete Document Type "' || l_code || '" because ' || l_wf_cnt ||
                ' workflow(s) reference it. Delete unused workflows first.');
        end if;

        select count(*)
          into l_used_nf_cnt
          from df_number_format
         where type_id = p_type_id
           and (nvl(last_number, 0) > 0 or last_period is not null);
        if l_used_nf_cnt > 0 then
            raise_application_error(-20537,
                'Cannot delete Document Type "' || l_code || '" because document serial numbers have already been issued.');
        end if;

        delete from df_number_format
         where type_id = p_type_id
           and nvl(last_number, 0) = 0
           and last_period is null;

        delete from df_document_type where type_id = p_type_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_df_del_doc_type;
            raise;
    end delete_document_type;

    -- -------------------------------------------------------------------------
    -- Transactional Save: Number Format (Global Template or Scoped Override)
    -- -------------------------------------------------------------------------
    procedure save_number_format_json(
        p_payload          in  clob,
        p_number_format_id out number
    ) is
        l_obj            json_object_t;
        l_fmt_id         number;
        l_type_id        number;
        l_company_id     number;
        l_company_code   varchar2(30);
        l_location_id    number;
        l_location_code  varchar2(30);
        l_prefix         varchar2(20);
        l_reset_type     varchar2(10);
        l_format_mask    varchar2(100);
        l_seq_width      number;
        l_active_yn      varchar2(1);
        l_existing       df_number_format%rowtype;
    begin
        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20504, 'Empty number format payload.');
        end if;

        l_obj := json_object_t.parse(p_payload);

        l_fmt_id        := json_num(l_obj, 'number_format_id', 'Number Format ID');
        l_type_id       := json_num(l_obj, 'type_id', 'Document Type');
        l_company_id    := json_num(l_obj, 'company_id', 'Company');
        l_company_code  := upper(substr(json_str(l_obj, 'company_code'), 1, 30));
        l_location_id   := json_num(l_obj, 'location_id', 'Location');
        l_location_code := upper(substr(json_str(l_obj, 'location_code'), 1, 30));
        l_prefix        := upper(substr(json_str(l_obj, 'prefix'), 1, 20));
        l_reset_type    := nvl(upper(json_str(l_obj, 'reset_type')), 'MONTHLY');
        l_format_mask   := trim(json_str(l_obj, 'format_mask'));
        l_seq_width     := nvl(json_num(l_obj, 'sequence_width', 'Sequence Width'), 5);
        l_active_yn     := nvl(upper(json_str(l_obj, 'active_yn')), 'Y');

        -- Resolve canonical HR codes when organization IDs are provided
        if l_company_id is null then
            l_company_code := null;
        elsif l_company_code is null then
            begin
                select upper(substr(nvl(trim(code), trim(name)), 1, 30))
                  into l_company_code
                  from company
                 where id = l_company_id;
            exception
                when no_data_found then null;
            end;
        end if;

        if l_location_id is null then
            l_location_code := null;
        elsif l_location_code is null then
            begin
                select upper(substr(nvl(trim(code), trim(name)), 1, 30))
                  into l_location_code
                  from branch_depo
                 where id = l_location_id;
            exception
                when no_data_found then null;
            end;
        end if;

        savepoint sp_df_save_num_fmt;

        if l_fmt_id is null then
            insert into df_number_format (
                type_id,
                company_id,
                company_code,
                location_id,
                location_code,
                prefix,
                reset_type,
                format_mask,
                sequence_width,
                last_period,
                last_number,
                active_yn
            ) values (
                l_type_id,
                l_company_id,
                l_company_code,
                l_location_id,
                l_location_code,
                l_prefix,
                l_reset_type,
                l_format_mask,
                l_seq_width,
                null,
                0,
                l_active_yn
            ) returning number_format_id into l_fmt_id;
        else
            begin
                select *
                  into l_existing
                  from df_number_format
                 where number_format_id = l_fmt_id
                   for update;
            exception
                when no_data_found then
                    raise_application_error(-20531, 'Number Format not found: ' || l_fmt_id);
            end;

            -- Protect scope reassignment once serial numbers have already been issued
            if nvl(l_existing.last_number, 0) > 0 then
                if l_existing.type_id <> nvl(l_type_id, -1)
                   or nvl(l_existing.company_id, -1) <> nvl(l_company_id, -1)
                   or nvl(l_existing.location_id, -1) <> nvl(l_location_id, -1) then
                    raise_application_error(-20532,
                        'Scope (Document Type, Company, Location) cannot be changed after ' ||
                        l_existing.last_number || ' serial number(s) have been issued. Create a new scoped format instead.');
                end if;
            end if;

            update df_number_format
               set type_id        = l_type_id,
                   company_id     = l_company_id,
                   company_code   = l_company_code,
                   location_id    = l_location_id,
                   location_code  = l_location_code,
                   prefix         = l_prefix,
                   reset_type     = l_reset_type,
                   format_mask    = l_format_mask,
                   sequence_width = l_seq_width,
                   active_yn      = l_active_yn
             where number_format_id = l_fmt_id;
        end if;

        validate_number_format(l_fmt_id);
        p_number_format_id := l_fmt_id;
    exception
        when dup_val_on_index then
            rollback to sp_df_save_num_fmt;
            raise_application_error(-20530,
                'A number format already exists for this Document Type, Company, and Location scope.');
        when others then
            rollback to sp_df_save_num_fmt;
            raise;
    end save_number_format_json;

    -- -------------------------------------------------------------------------
    -- Activate / Deactivate Number Format
    -- -------------------------------------------------------------------------
    procedure toggle_number_format_active(
        p_number_format_id in number,
        p_target_yn        in varchar2
    ) is
        l_target varchar2(1) := upper(trim(p_target_yn));
    begin
        if l_target not in ('Y', 'N') then
            raise_application_error(-20529, 'Target Active flag must be Y or N.');
        end if;

        savepoint sp_df_toggle_num_fmt;

        update df_number_format
           set active_yn = l_target
         where number_format_id = p_number_format_id;

        if sql%rowcount = 0 then
            raise_application_error(-20531, 'Number Format not found: ' || p_number_format_id);
        end if;

        validate_number_format(p_number_format_id);
    exception
        when others then
            rollback to sp_df_toggle_num_fmt;
            raise;
    end toggle_number_format_active;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Number Format (Only When Zero Serials Have Been Issued)
    -- -------------------------------------------------------------------------
    procedure delete_number_format(
        p_number_format_id in number,
        p_emp_id           in number default null
    ) is
        l_nf      df_number_format%rowtype;
        l_started boolean := false;
    begin
        savepoint sp_df_del_num_fmt;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete number formats');
        l_started := true;

        begin
            select *
              into l_nf
              from df_number_format
             where number_format_id = p_number_format_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20531, 'Number Format not found: ' || p_number_format_id);
        end;

        if nvl(l_nf.last_number, 0) > 0 or l_nf.last_period is not null then
            raise_application_error(-20538,
                'Cannot delete Number Format because serial numbers have already been issued (Last #' ||
                nvl(l_nf.last_number, 0) || ', period ' || nvl(l_nf.last_period, '-') || '). Deactivate it instead.');
        end if;

        delete from df_number_format where number_format_id = p_number_format_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_df_del_num_fmt;
            raise;
    end delete_number_format;

    -- -------------------------------------------------------------------------
    -- One-click provision of a Global Default Template for a Document Type
    -- -------------------------------------------------------------------------
    procedure provision_default_format(
        p_type_id          in  number,
        p_number_format_id out number
    ) is
        l_dt     df_document_type%rowtype;
        l_fmt_id number;
    begin
        begin
            select *
              into l_dt
              from df_document_type
             where type_id = p_type_id;
        exception
            when no_data_found then
                raise_application_error(-20519, 'Document Type not found: ' || p_type_id);
        end;

        savepoint sp_df_prov_fmt;

        begin
            select number_format_id
              into l_fmt_id
              from df_number_format
             where type_id = p_type_id
               and company_id is null
               and location_id is null
               for update;

            -- Reactivate if an inactive global template already exists
            update df_number_format
               set active_yn = 'Y'
             where number_format_id = l_fmt_id;
        exception
            when no_data_found then
                insert into df_number_format (
                    type_id,
                    company_id,
                    company_code,
                    location_id,
                    location_code,
                    prefix,
                    reset_type,
                    format_mask,
                    sequence_width,
                    last_period,
                    last_number,
                    active_yn
                ) values (
                    p_type_id,
                    null,
                    null,
                    null,
                    null,
                    l_dt.number_prefix,
                    'MONTHLY',
                    '{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}',
                    5,
                    null,
                    0,
                    'Y'
                ) returning number_format_id into l_fmt_id;
        end;

        validate_number_format(l_fmt_id);
        p_number_format_id := l_fmt_id;
    exception
        when others then
            rollback to sp_df_prov_fmt;
            raise;
    end provision_default_format;

end pkg_df_document_type_api;
/

-- =============================================================================
-- BEGIN: 20_role_assignment_api.sql
-- =============================================================================
-- =============================================================================
-- Roles and Role Assignments Master Setup API (Oracle 19c / APEX 21.2 - Pages 104 and 105)
-- Objects created:
--   1. V_DF_ROLE_ADMIN  (role master view with coverage, assignment, and workflow usage counts)
--   2. PKG_DF_ROLE_API  (pure DB validation, JSON providers, HR employee search, atomic DML)
--
-- Existing views leveraged (no breaking changes):
--   - V_DF_ROLE_ASSIGNMENT_ADMIN (from 07_apex_views.sql / df_role_assignment.sql)
--   - V_DF_COMPANY, V_DF_BRANCH_DEPO, V_DF_DEPARTMENT (from 07_apex_views.sql)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - UI files live under apex_pages_104_105_roles/.
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace view v_df_role_admin as
select r.role_id,
       r.role_code,
       r.role_name,
       r.active_yn,
       case
           when upper(r.role_code) in ('DEPT_HEAD', 'CONCERNED_ED') then 'Y'
           else 'N'
       end is_system_role_yn,
       (select count(*)
          from v_df_role_assignment_admin ra
         where ra.role_id = r.role_id
           and ra.effective_status = 'CURRENT'
           and ra.emp_active_yn = 'Y') current_assignment_count,
       (select count(*)
          from df_role_assignment ra
         where ra.role_id = r.role_id) total_assignment_count,
       (select count(*)
          from df_workflow_step ws
         where (ws.actor_type = 'ROLE' and upper(ws.actor_id) = upper(r.role_code))
            or (ws.actor_type = 'DEPT_HEAD' and upper(r.role_code) = 'DEPT_HEAD')
            or (ws.actor_type = 'CONCERNED_ED' and upper(r.role_code) = 'CONCERNED_ED')) workflow_step_usage_count,
       (select count(*)
          from df_approval_rule_step ars
         where (ars.actor_type = 'ROLE' and upper(ars.actor_id) = upper(r.role_code))
            or (ars.actor_type = 'DEPT_HEAD' and upper(r.role_code) = 'DEPT_HEAD')
            or (ars.actor_type = 'CONCERNED_ED' and upper(r.role_code) = 'CONCERNED_ED')) approval_step_usage_count,
       (select count(*)
          from df_document_route dr
         where dr.assigned_role_id = r.role_id) route_usage_count,
       case
           when upper(r.role_code) in ('DEPT_HEAD', 'CONCERNED_ED')
             or exists (select 1 from df_role_assignment ra where ra.role_id = r.role_id)
             or exists (select 1 from df_document_route dr where dr.assigned_role_id = r.role_id)
             or exists (select 1 from df_workflow_step ws
                         where ws.actor_type = 'ROLE' and upper(ws.actor_id) = upper(r.role_code))
             or exists (select 1 from df_approval_rule_step ars
                         where ars.actor_type = 'ROLE' and upper(ars.actor_id) = upper(r.role_code))
           then 'Y'
           else 'N'
       end code_locked_yn,
       case
           when r.active_yn = 'N' then 'INACTIVE'
           when not exists (
               select 1
                 from v_df_role_assignment_admin ra
                where ra.role_id = r.role_id
                  and ra.effective_status = 'CURRENT'
                  and ra.emp_active_yn = 'Y'
           ) then 'UNASSIGNED'
           else 'COVERED'
       end coverage_status,
       case
           when upper(r.role_code) in ('DEPT_HEAD', 'CONCERNED_ED')
             or exists (select 1 from df_role_assignment ra where ra.role_id = r.role_id)
             or exists (select 1 from df_delegation dl where dl.role_id = r.role_id)
             or exists (select 1 from df_document_route dr where dr.assigned_role_id = r.role_id)
             or exists (select 1 from df_workflow_step ws
                         where ws.actor_type = 'ROLE' and upper(ws.actor_id) = upper(r.role_code))
             or exists (select 1 from df_approval_rule_step ars
                         where ars.actor_type = 'ROLE' and upper(ars.actor_id) = upper(r.role_code))
           then 'N'
           else 'Y'
       end can_delete_yn,
       r.created_by,
       r.created_at
  from df_role r;

create or replace package pkg_df_role_api authid definer as
    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN
    procedure emit_clob(p_clob in clob);

    -- Server-side validations
    procedure validate_role(p_role_id in number);
    procedure validate_role_assignment(p_assignment_id in number);

    -- Page 104 (Roles Master) bootstrap and JSON writer
    function get_roles_bootstrap_json return clob;
    procedure write_roles_data_json;

    -- Page 105 (Role Assignments) bootstrap, JSON writer, and HR employee search
    function get_role_assignments_bootstrap_json(p_filter_role_id in number default null) return clob;
    procedure write_role_assignments_data_json;
    procedure write_employee_search_json(p_query in varchar2);

    -- Transactional Role operations (Page 104)
    procedure save_role_json(
        p_payload in  clob,
        p_role_id out number
    );

    procedure toggle_role_active(
        p_role_id   in number,
        p_target_yn in varchar2
    );

    procedure delete_role(
        p_role_id in number,
        p_emp_id  in number default null
    );

    -- Transactional Role Assignment operations (Page 105)
    procedure save_role_assignment_json(
        p_payload       in  clob,
        p_assignment_id out number
    );

    procedure toggle_assignment_active(
        p_assignment_id in number,
        p_target_yn     in varchar2
    );

    procedure delete_role_assignment(
        p_assignment_id in number,
        p_emp_id        in number default null
    );

    -- Super Admin delete helpers for Delegations and App User aliases
    procedure delete_delegation(
        p_delegation_id in number,
        p_emp_id        in number default null
    );

    procedure delete_app_user(
        p_app_user_id in number,
        p_emp_id      in number default null
    );
end pkg_df_role_api;
/

create or replace package body pkg_df_role_api as

    -- -------------------------------------------------------------------------
    -- Internal JSON parsing helpers (Oracle 19c JSON_OBJECT_T)
    -- -------------------------------------------------------------------------
    function json_str(p_obj in json_object_t, p_key in varchar2) return varchar2 is
        l_elem json_element_t;
    begin
        if not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_string then
            return trim(p_obj.get_string(p_key));
        end if;
        return trim(l_elem.to_string);
    end json_str;

    function json_num(
        p_obj        in json_object_t,
        p_key        in varchar2,
        p_field_name in varchar2
    ) return number is
        l_elem json_element_t;
        l_raw  varchar2(200);
    begin
        if not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_number then
            return p_obj.get_number(p_key);
        end if;
        l_raw := trim(replace(p_obj.get_string(p_key), ',', ''));
        if l_raw is null then
            return null;
        end if;
        return to_number(l_raw, '999999999999999999999999D9999999999', 'NLS_NUMERIC_CHARACTERS=''.,''');
    exception
        when value_error then
            begin
                return to_number(l_raw);
            exception
                when value_error then
                    raise_application_error(-20601, p_field_name || ' must be a valid number.');
            end;
    end json_num;

    function json_date(
        p_obj        in json_object_t,
        p_key        in varchar2,
        p_field_name in varchar2
    ) return date is
        l_raw varchar2(50);
    begin
        l_raw := json_str(p_obj, p_key);
        if l_raw is null then
            return null;
        end if;
        return to_date(substr(l_raw, 1, 10), 'YYYY-MM-DD');
    exception
        when others then
            raise_application_error(-20602, p_field_name || ' must be a valid date (YYYY-MM-DD).');
    end json_date;

    -- -------------------------------------------------------------------------
    -- Safe CLOB streaming helper
    -- -------------------------------------------------------------------------
    procedure emit_clob(p_clob in clob) is
        l_len    pls_integer := nvl(dbms_lob.getlength(p_clob), 0);
        l_offset pls_integer := 1;
        l_chunk  pls_integer := 8000;
    begin
        while l_offset <= l_len loop
            sys.htp.prn(dbms_lob.substr(p_clob, l_chunk, l_offset));
            l_offset := l_offset + l_chunk;
        end loop;
    end emit_clob;

    -- -------------------------------------------------------------------------
    -- Server-side Role Validation
    -- -------------------------------------------------------------------------
    procedure validate_role(p_role_id in number) is
        l_role df_role%rowtype;
        l_dup  number;
    begin
        select *
          into l_role
          from df_role
         where role_id = p_role_id;

        if trim(l_role.role_code) is null then
            raise_application_error(-20610, 'Role Code is required.');
        end if;

        if not regexp_like(l_role.role_code, '^[A-Z0-9][A-Z0-9_-]{1,39}$') then
            raise_application_error(-20611,
                'Role Code must be 2-40 characters using uppercase letters, digits, underscore (_), or hyphen (-).');
        end if;

        if trim(l_role.role_name) is null then
            raise_application_error(-20612, 'Role Name is required.');
        end if;

        if l_role.active_yn not in ('Y', 'N') then
            raise_application_error(-20613, 'Role Active flag must be Y or N.');
        end if;

        select count(*)
          into l_dup
          from df_role x
         where x.role_id <> l_role.role_id
           and upper(x.role_code) = upper(l_role.role_code);

        if l_dup > 0 then
            raise_application_error(-20614,
                'Another role already uses Role Code "' || l_role.role_code || '".');
        end if;
    exception
        when no_data_found then
            raise_application_error(-20615, 'Role not found: ' || p_role_id);
    end validate_role;

    -- -------------------------------------------------------------------------
    -- Server-side Role Assignment Validation
    -- Mirrors PKG_DF_ACTOR.GET_ROLE_EMPLOYEE resolution rules:
    --   specificity (0..4) DESC -> priority_no ASC -> effective_from DESC -> assignment_id
    -- -------------------------------------------------------------------------
    procedure validate_role_assignment(p_assignment_id in number) is
        l_ra       df_role_assignment%rowtype;
        l_role_cnt number;
        l_emp_cnt  number;
        l_same_emp number;
        l_tie_cnt  number;
    begin
        select *
          into l_ra
          from df_role_assignment
         where assignment_id = p_assignment_id;

        if l_ra.role_id is null then
            raise_application_error(-20620, 'Role is required.');
        end if;

        select count(*)
          into l_role_cnt
          from df_role
         where role_id = l_ra.role_id;

        if l_role_cnt = 0 then
            raise_application_error(-20621, 'Selected Role does not exist.');
        end if;

        if l_ra.emp_id is null then
            raise_application_error(-20622, 'Employee is required.');
        end if;

        if l_ra.priority_no is null
           or l_ra.priority_no < 1
           or l_ra.priority_no <> trunc(l_ra.priority_no) then
            raise_application_error(-20623, 'Priority Number must be a whole number of at least 1.');
        end if;

        if l_ra.effective_from is null then
            raise_application_error(-20624, 'Effective From date is required.');
        end if;

        if l_ra.effective_to is not null and l_ra.effective_to < l_ra.effective_from then
            raise_application_error(-20625, 'Effective To cannot be earlier than Effective From.');
        end if;

        if l_ra.active_yn not in ('Y', 'N') then
            raise_application_error(-20626, 'Active flag must be Y or N.');
        end if;

        -- Validate active HR employee (matches DF_ROLE_ASSIGNMENT_EMPLOYEE_CK trigger)
        select count(*)
          into l_emp_cnt
          from employees e
         where e.id = l_ra.emp_id
           and nvl(e.status, 0) = 1;

        if l_emp_cnt <> 1 then
            raise_application_error(-20627,
                'Employee ID "' || l_ra.emp_id || '" must match one active row in EMPLOYEES.');
        end if;

        if l_ra.active_yn = 'Y' then
            -- Guard 1: Same employee cannot hold overlapping active assignments for the exact same role + scope
            select count(*)
              into l_same_emp
              from df_role_assignment x
             where x.assignment_id <> l_ra.assignment_id
               and x.role_id = l_ra.role_id
               and x.emp_id = l_ra.emp_id
               and x.active_yn = 'Y'
               and nvl(x.company_id, -1)    = nvl(l_ra.company_id, -1)
               and nvl(x.unit_id, -1)       = nvl(l_ra.unit_id, -1)
               and nvl(x.location_id, -1)   = nvl(l_ra.location_id, -1)
               and nvl(x.department_id, -1) = nvl(l_ra.department_id, -1)
               and nvl(x.effective_to, date '2999-12-31') >= l_ra.effective_from
               and nvl(l_ra.effective_to, date '2999-12-31') >= x.effective_from;

            if l_same_emp > 0 then
                raise_application_error(-20628,
                    'Employee ID "' || l_ra.emp_id ||
                    '" already has an overlapping active assignment for this role and exact organizational scope.');
            end if;

            -- Guard 2: Prevent ambiguous resolution ties (same role, exact scope, same priority, overlapping dates)
            select count(*)
              into l_tie_cnt
              from df_role_assignment x
             where x.assignment_id <> l_ra.assignment_id
               and x.role_id = l_ra.role_id
               and x.active_yn = 'Y'
               and x.priority_no = l_ra.priority_no
               and nvl(x.company_id, -1)    = nvl(l_ra.company_id, -1)
               and nvl(x.unit_id, -1)       = nvl(l_ra.unit_id, -1)
               and nvl(x.location_id, -1)   = nvl(l_ra.location_id, -1)
               and nvl(x.department_id, -1) = nvl(l_ra.department_id, -1)
               and nvl(x.effective_to, date '2999-12-31') >= l_ra.effective_from
               and nvl(l_ra.effective_to, date '2999-12-31') >= x.effective_from;

            if l_tie_cnt > 0 then
                raise_application_error(-20629,
                    'Another active assignment already exists for this role, exact scope, priority (' ||
                    l_ra.priority_no || '), and overlapping dates. Use a distinct Priority number or end-date the previous assignment.');
            end if;
        end if;
    exception
        when no_data_found then
            raise_application_error(-20630, 'Role assignment not found: ' || p_assignment_id);
    end validate_role_assignment;

    -- -------------------------------------------------------------------------
    -- Page 104 JSON Data Writer (KPIs + Roles)
    -- -------------------------------------------------------------------------
    procedure write_roles_data_json is
        l_total_roles       number := 0;
        l_active_roles      number := 0;
        l_covered_roles     number := 0;
        l_unassigned_roles  number := 0;
        l_curr_assignments  number := 0;
    begin
        select count(*),
               count(case when active_yn = 'Y' then 1 end),
               count(case when coverage_status = 'COVERED' then 1 end),
               count(case when coverage_status = 'UNASSIGNED' then 1 end),
               nvl(sum(current_assignment_count), 0)
          into l_total_roles, l_active_roles, l_covered_roles, l_unassigned_roles, l_curr_assignments
          from v_df_role_admin;

        apex_json.write('is_super_admin', pkg_df_security.is_super_admin = 'Y');

        apex_json.open_object('kpis');
        apex_json.write('total_roles',        l_total_roles);
        apex_json.write('active_roles',       l_active_roles);
        apex_json.write('covered_roles',      l_covered_roles);
        apex_json.write('unassigned_roles',   l_unassigned_roles);
        apex_json.write('curr_assignments',   l_curr_assignments);
        apex_json.close_object;

        apex_json.open_array('roles');
        for r in (
            select *
              from v_df_role_admin
             order by case when active_yn = 'Y' then 0 else 1 end,
                      case when is_system_role_yn = 'Y' then 0 else 1 end,
                      upper(role_name),
                      role_id
        ) loop
            apex_json.open_object;
            apex_json.write('role_id',                   r.role_id);
            apex_json.write('role_code',                 r.role_code);
            apex_json.write('role_name',                 r.role_name);
            apex_json.write('active_yn',                 r.active_yn);
            apex_json.write('is_system_role_yn',         r.is_system_role_yn);
            apex_json.write('current_assignment_count',  r.current_assignment_count);
            apex_json.write('total_assignment_count',    r.total_assignment_count);
            apex_json.write('workflow_step_usage_count', r.workflow_step_usage_count);
            apex_json.write('approval_step_usage_count', r.approval_step_usage_count);
            apex_json.write('route_usage_count',         r.route_usage_count);
            apex_json.write('code_locked_yn',            r.code_locked_yn);
            apex_json.write('coverage_status',           r.coverage_status);
            apex_json.write('can_delete_yn',             r.can_delete_yn);
            apex_json.write('created_by',                r.created_by);
            apex_json.write('created_at',                to_char(r.created_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.close_object;
        end loop;
        apex_json.close_array;
    end write_roles_data_json;

    function get_roles_bootstrap_json return clob is
        l_json_clob clob;
    begin
        apex_json.initialize_clob_output;
        apex_json.open_object;
        apex_json.write('page105_url', apex_page.get_url(p_page => 105));
        apex_json.write('page109_url', apex_page.get_url(p_page => 109));
        apex_json.write('page113_url', apex_page.get_url(p_page => 113));
        write_roles_data_json;
        apex_json.close_object;
        l_json_clob := apex_json.get_clob_output;
        apex_json.free_output;
        return l_json_clob;
    exception
        when others then
            apex_json.free_output;
            raise;
    end get_roles_bootstrap_json;

    -- -------------------------------------------------------------------------
    -- Page 105 JSON Data Writer (KPIs + Roles summary + Role Assignments)
    -- -------------------------------------------------------------------------
    procedure write_role_assignments_data_json is
        l_total_asg        number := 0;
        l_curr_asg         number := 0;
        l_non_curr_asg     number := 0;
        l_hr_alerts        number := 0;
        l_unassigned_roles number := 0;
    begin
        select count(*),
               count(case when effective_status = 'CURRENT' then 1 end),
               count(case when effective_status <> 'CURRENT' then 1 end),
               count(case when effective_status = 'CURRENT' and emp_active_yn <> 'Y' then 1 end)
          into l_total_asg, l_curr_asg, l_non_curr_asg, l_hr_alerts
          from v_df_role_assignment_admin;

        select count(*)
          into l_unassigned_roles
          from v_df_role_admin
         where coverage_status = 'UNASSIGNED';

        apex_json.write('is_super_admin', pkg_df_security.is_super_admin = 'Y');

        apex_json.open_object('kpis');
        apex_json.write('total_assignments',    l_total_asg);
        apex_json.write('current_assignments',  l_curr_asg);
        apex_json.write('non_curr_assignments', l_non_curr_asg);
        apex_json.write('hr_alerts',            l_hr_alerts);
        apex_json.write('unassigned_roles',     l_unassigned_roles);
        apex_json.close_object;

        -- Roles summary (for filters, dropdowns, and uncovered role alerts)
        apex_json.open_array('roles');
        for r in (
            select role_id, role_code, role_name, active_yn,
                   current_assignment_count, coverage_status
              from v_df_role_admin
             order by case when active_yn = 'Y' then 0 else 1 end,
                      upper(role_name),
                      role_id
        ) loop
            apex_json.open_object;
            apex_json.write('role_id',                  r.role_id);
            apex_json.write('role_code',                r.role_code);
            apex_json.write('role_name',                r.role_name);
            apex_json.write('active_yn',                r.active_yn);
            apex_json.write('current_assignment_count', r.current_assignment_count);
            apex_json.write('coverage_status',          r.coverage_status);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Role Assignments (ordered by runtime resolution precedence within role)
        apex_json.open_array('assignments');
        for a in (
            select *
              from v_df_role_assignment_admin
             order by upper(role_code),
                      case effective_status
                          when 'CURRENT'  then 1
                          when 'FUTURE'   then 2
                          when 'INACTIVE' then 3
                          else 4
                      end,
                      scope_specificity desc,
                      priority_no asc,
                      effective_from desc,
                      assignment_id asc
        ) loop
            apex_json.open_object;
            apex_json.write('assignment_id',       a.assignment_id);
            apex_json.write('role_id',             a.role_id);
            apex_json.write('role_code',           a.role_code);
            apex_json.write('role_name',           a.role_name);
            apex_json.write('emp_id',              a.emp_id);
            apex_json.write('emp_code',            nvl(a.emp_code, to_char(a.emp_id)));
            apex_json.write('employee_name',       nvl(a.employee_name, nvl(a.emp_code, to_char(a.emp_id))));
            apex_json.write('designation_name',    a.designation_name);
            apex_json.write('email',               a.email);
            apex_json.write('emp_active_yn',       a.emp_active_yn);
            apex_json.write('company_id',          a.company_id);
            apex_json.write('company_code',        a.company_code);
            apex_json.write('unit_id',             a.unit_id);
            apex_json.write('unit_code',           a.unit_code);
            apex_json.write('location_id',         a.location_id);
            apex_json.write('location_code',       a.location_code);
            apex_json.write('department_id',       a.department_id);
            apex_json.write('department_code',     a.department_code);
            apex_json.write('scope_specificity',   a.scope_specificity);
            apex_json.write('scope_summary',       a.scope_summary);
            apex_json.write('priority_no',         a.priority_no);
            apex_json.write('effective_from',      to_char(a.effective_from, 'YYYY-MM-DD'));
            apex_json.write('effective_to',        to_char(a.effective_to, 'YYYY-MM-DD'));
            apex_json.write('effective_from_disp', to_char(a.effective_from, 'DD-Mon-YYYY'));
            apex_json.write('effective_to_disp',   case when a.effective_to is null then 'Open-ended'
                                                        else to_char(a.effective_to, 'DD-Mon-YYYY') end);
            apex_json.write('active_yn',           a.active_yn);
            apex_json.write('effective_status',    a.effective_status);
            apex_json.write('tx_usage_count',      a.tx_usage_count);
            apex_json.write('can_delete_yn',       a.can_delete_yn);
            apex_json.write('created_by',          a.created_by);
            apex_json.write('created_at',          to_char(a.created_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.close_object;
        end loop;
        apex_json.close_array;
    end write_role_assignments_data_json;

    -- -------------------------------------------------------------------------
    -- Fast Active HR Employee Search (capped at 25 rows, includes org scope IDs)
    -- -------------------------------------------------------------------------
    procedure write_employee_search_json(p_query in varchar2) is
        l_q varchar2(120) := upper(trim(p_query));
    begin
        apex_json.open_array('employees');
        if l_q is not null and length(l_q) >= 1 then
            for e in (
                select emp.id employee_id,
                       upper(emp.emp_id) emp_code,
                       trim(emp.f_name || ' ' || emp.l_name) employee_name,
                       trim(des.designation) designation_name,
                       trim(dep.dept_name) department_name,
                       emp.email,
                       emp.com_id company_id,
                       trim(co.code) company_code,
                       emp.branch_id unit_id,
                       trim(br.code) unit_code,
                       emp.loc_id location_id,
                       trim(loc.code) location_code,
                       emp.dept_id department_id
                  from employees emp
                  left join designations des on des.id = emp.desig_id
                  left join departments dep on dep.id = emp.dept_id
                  left join company co on co.id = emp.com_id
                  left join branch_depo br on br.id = emp.branch_id
                  left join branch_depo loc on loc.id = emp.loc_id
                 where nvl(emp.status, 0) = 1
                   and (to_char(emp.id) = l_q
                     or upper(emp.emp_id) like '%' || l_q || '%'
                     or upper(trim(emp.f_name || ' ' || emp.l_name)) like '%' || l_q || '%'
                     or upper(nvl(des.designation, ' ')) like '%' || l_q || '%'
                     or upper(nvl(dep.dept_name, ' ')) like '%' || l_q || '%'
                     or upper(nvl(emp.email, ' ')) like '%' || l_q || '%')
                 order by case when upper(emp.emp_id) like l_q || '%' or to_char(emp.id) = l_q then 0 else 1 end,
                          trim(emp.f_name || ' ' || emp.l_name),
                          emp.id
                 fetch first 25 rows only
            ) loop
                apex_json.open_object;
                apex_json.write('id',               e.employee_id);
                apex_json.write('code',             nvl(e.emp_code, to_char(e.employee_id)));
                apex_json.write('name',             nvl(e.employee_name, nvl(e.emp_code, to_char(e.employee_id))));
                apex_json.write('designation_name', e.designation_name);
                apex_json.write('department_name',  e.department_name);
                apex_json.write('email',            e.email);
                apex_json.write('company_id',       e.company_id);
                apex_json.write('company_code',     e.company_code);
                apex_json.write('unit_id',          e.unit_id);
                apex_json.write('unit_code',        e.unit_code);
                apex_json.write('location_id',      e.location_id);
                apex_json.write('location_code',    e.location_code);
                apex_json.write('department_id',    e.department_id);
                apex_json.close_object;
            end loop;
        end if;
        apex_json.close_array;
    end write_employee_search_json;

    -- -------------------------------------------------------------------------
    -- Page 105 Bootstrap JSON Provider (HRMS COMPANY, BRANCH_DEPO, DEPARTMENTS)
    -- -------------------------------------------------------------------------
    function get_role_assignments_bootstrap_json(p_filter_role_id in number default null) return clob is
        l_json_clob clob;
    begin
        apex_json.initialize_clob_output;
        apex_json.open_object;
        apex_json.write('today',          to_char(trunc(sysdate), 'YYYY-MM-DD'));
        apex_json.write('filter_role_id', p_filter_role_id);
        apex_json.write('page104_url',    apex_page.get_url(p_page => 104));
        apex_json.write('page109_url',    apex_page.get_url(p_page => 109));
        apex_json.write('page113_url',    apex_page.get_url(p_page => 113));

        write_role_assignments_data_json;

        apex_json.open_array('companies');
        for c in (
            select company_id, company_code, display_label
              from v_df_company
             order by display_label, company_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    c.company_id);
            apex_json.write('code',  c.company_code);
            apex_json.write('label', c.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('units');
        for u in (
            select branch_depo_id, branch_code, display_label
              from v_df_branch_depo
             order by is_depo, display_label, branch_depo_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    u.branch_depo_id);
            apex_json.write('code',  u.branch_code);
            apex_json.write('label', u.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('locations');
        for l in (
            select branch_depo_id, branch_code, display_label
              from v_df_branch_depo
             order by is_depo, display_label, branch_depo_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    l.branch_depo_id);
            apex_json.write('code',  l.branch_code);
            apex_json.write('label', l.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('departments');
        for d in (
            select department_id, department_name, company_id, display_label
              from v_df_department
             order by display_label, department_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',         d.department_id);
            apex_json.write('code',       d.department_name);
            apex_json.write('company_id', d.company_id);
            apex_json.write('label',      d.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.close_object;
        l_json_clob := apex_json.get_clob_output;
        apex_json.free_output;
        return l_json_clob;
    exception
        when others then
            apex_json.free_output;
            raise;
    end get_role_assignments_bootstrap_json;

    -- -------------------------------------------------------------------------
    -- Transactional Save: Role (DF_ROLE)
    -- -------------------------------------------------------------------------
    procedure save_role_json(
        p_payload in  clob,
        p_role_id out number
    ) is
        l_obj       json_object_t;
        l_role_id   number;
        l_role_code varchar2(40);
        l_role_name varchar2(120);
        l_active_yn varchar2(1);
        l_existing  v_df_role_admin%rowtype;
        l_actor     varchar2(255) := coalesce(
            sys_context('APEX$SESSION', 'APP_USER'),
            sys_context('USERENV', 'SESSION_USER')
        );
    begin
        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20603, 'Empty role payload.');
        end if;

        l_obj       := json_object_t.parse(p_payload);
        l_role_id   := json_num(l_obj, 'role_id', 'Role ID');
        l_role_code := upper(substr(json_str(l_obj, 'role_code'), 1, 40));
        l_role_name := substr(json_str(l_obj, 'role_name'), 1, 120);
        l_active_yn := nvl(upper(json_str(l_obj, 'active_yn')), 'Y');

        savepoint sp_df_save_role;

        if l_role_id is null then
            insert into df_role (
                role_code,
                role_name,
                active_yn,
                created_by
            ) values (
                l_role_code,
                l_role_name,
                l_active_yn,
                l_actor
            ) returning role_id into l_role_id;
        else
            begin
                select *
                  into l_existing
                  from v_df_role_admin
                 where role_id = l_role_id;
            exception
                when no_data_found then
                    raise_application_error(-20615, 'Role not found: ' || l_role_id);
            end;

            if l_existing.code_locked_yn = 'Y'
               and upper(nvl(l_role_code, '~')) <> upper(l_existing.role_code) then
                raise_application_error(-20616,
                    'Role Code "' || l_existing.role_code ||
                    '" is locked because it is a system role or already referenced by assignments, workflows, or routes.');
            end if;

            update df_role
               set role_code = l_role_code,
                   role_name = l_role_name,
                   active_yn = l_active_yn
             where role_id = l_role_id;
        end if;

        validate_role(l_role_id);
        p_role_id := l_role_id;
    exception
        when dup_val_on_index then
            rollback to sp_df_save_role;
            raise_application_error(-20614, 'Another role already uses Role Code "' || l_role_code || '".');
        when others then
            rollback to sp_df_save_role;
            raise;
    end save_role_json;

    -- -------------------------------------------------------------------------
    -- Activate / Deactivate Role
    -- -------------------------------------------------------------------------
    procedure toggle_role_active(
        p_role_id   in number,
        p_target_yn in varchar2
    ) is
        l_target varchar2(1) := upper(trim(p_target_yn));
    begin
        if l_target not in ('Y', 'N') then
            raise_application_error(-20613, 'Target Active flag must be Y or N.');
        end if;

        savepoint sp_df_toggle_role;

        update df_role
           set active_yn = l_target
         where role_id = p_role_id;

        if sql%rowcount = 0 then
            raise_application_error(-20615, 'Role not found: ' || p_role_id);
        end if;

        validate_role(p_role_id);
    exception
        when others then
            rollback to sp_df_toggle_role;
            raise;
    end toggle_role_active;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Role (Only When Non-System and Zero References/Routes)
    -- -------------------------------------------------------------------------
    procedure delete_role(
        p_role_id in number,
        p_emp_id  in number default null
    ) is
        l_role      df_role%rowtype;
        l_cnt       number;
        l_started   boolean := false;
    begin
        savepoint sp_df_del_role;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete workflow roles');
        l_started := true;

        begin
            select *
              into l_role
              from df_role
             where role_id = p_role_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20615, 'Role not found: ' || p_role_id);
        end;

        if upper(l_role.role_code) in ('DEPT_HEAD', 'CONCERNED_ED') then
            raise_application_error(-20635,
                'System role "' || l_role.role_code || '" cannot be deleted.');
        end if;

        select count(*) into l_cnt from df_document_route where assigned_role_id = p_role_id;
        if l_cnt > 0 then
            raise_application_error(-20636,
                'Cannot delete role "' || l_role.role_code || '" because ' || l_cnt ||
                ' document route transaction(s) reference it. Deactivate it instead.');
        end if;

        select count(*) into l_cnt from df_role_assignment where role_id = p_role_id;
        if l_cnt > 0 then
            raise_application_error(-20637,
                'Cannot delete role "' || l_role.role_code || '" because ' || l_cnt ||
                ' role assignment(s) exist. Delete unused assignments first.');
        end if;

        select count(*) into l_cnt from df_delegation where role_id = p_role_id;
        if l_cnt > 0 then
            raise_application_error(-20638,
                'Cannot delete role "' || l_role.role_code || '" because ' || l_cnt ||
                ' delegation(s) reference it.');
        end if;

        select (select count(*) from df_workflow_step
                 where actor_type = 'ROLE' and upper(actor_id) = upper(l_role.role_code)) +
               (select count(*) from df_approval_rule_step
                 where actor_type = 'ROLE' and upper(actor_id) = upper(l_role.role_code))
          into l_cnt
          from dual;
        if l_cnt > 0 then
            raise_application_error(-20639,
                'Cannot delete role "' || l_role.role_code || '" because ' || l_cnt ||
                ' workflow or approval policy step(s) reference it.');
        end if;

        delete from df_role where role_id = p_role_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_df_del_role;
            raise;
    end delete_role;

    -- -------------------------------------------------------------------------
    -- Transactional Save: Role Assignment (DF_ROLE_ASSIGNMENT)
    -- -------------------------------------------------------------------------
    procedure save_role_assignment_json(
        p_payload       in  clob,
        p_assignment_id out number
    ) is
        l_obj            json_object_t;
        l_asg_id         number;
        l_role_id        number;
        l_emp_raw        varchar2(60);
        l_emp_id         number;
        l_company_id     number;
        l_company_code   varchar2(30);
        l_unit_id        number;
        l_unit_code      varchar2(30);
        l_location_id    number;
        l_location_code  varchar2(30);
        l_department_id  number;
        l_department_cd  varchar2(200);
        l_priority_no    number;
        l_eff_from       date;
        l_eff_to         date;
        l_active_yn      varchar2(1);
        l_actor          varchar2(255) := coalesce(
            sys_context('APEX$SESSION', 'APP_USER'),
            sys_context('USERENV', 'SESSION_USER')
        );
    begin
        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20604, 'Empty role assignment payload.');
        end if;

        l_obj           := json_object_t.parse(p_payload);
        l_asg_id        := json_num(l_obj, 'assignment_id', 'Assignment ID');
        l_role_id       := json_num(l_obj, 'role_id', 'Role');
        l_emp_raw       := trim(json_str(l_obj, 'emp_id'));
        if l_emp_raw is not null then
            if regexp_like(l_emp_raw, '^\d+$') then
                l_emp_id := to_number(l_emp_raw);
            else
                begin
                    select e.id into l_emp_id
                      from employees e
                     where upper(e.emp_id) = upper(l_emp_raw)
                       and nvl(e.status, 0) = 1
                       and rownum = 1;
                exception
                    when no_data_found then
                        raise_application_error(-20627,
                            'Employee "' || upper(l_emp_raw) || '" was not found as an active row in EMPLOYEES.');
                end;
            end if;
        end if;
        l_company_id    := json_num(l_obj, 'company_id', 'Company');
        l_company_code  := substr(json_str(l_obj, 'company_code'), 1, 30);
        l_unit_id       := json_num(l_obj, 'unit_id', 'Unit');
        l_unit_code     := substr(json_str(l_obj, 'unit_code'), 1, 30);
        l_location_id   := json_num(l_obj, 'location_id', 'Location');
        l_location_code := substr(json_str(l_obj, 'location_code'), 1, 30);
        l_department_id := json_num(l_obj, 'department_id', 'Department');
        l_department_cd := substr(json_str(l_obj, 'department_code'), 1, 200);
        l_priority_no   := nvl(json_num(l_obj, 'priority_no', 'Priority Number'), 100);
        l_eff_from      := nvl(json_date(l_obj, 'effective_from', 'Effective From'), trunc(sysdate));
        l_eff_to        := json_date(l_obj, 'effective_to', 'Effective To');
        l_active_yn     := nvl(upper(json_str(l_obj, 'active_yn')), 'Y');

        -- Resolve canonical organization display codes from HR master tables
        if l_company_id is null then
            l_company_code := null;
        elsif l_company_code is null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30)
                  into l_company_code
                  from company
                 where id = l_company_id;
            exception when no_data_found then null;
            end;
        end if;

        if l_unit_id is null then
            l_unit_code := null;
        elsif l_unit_code is null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30)
                  into l_unit_code
                  from branch_depo
                 where id = l_unit_id;
            exception when no_data_found then null;
            end;
        end if;

        if l_location_id is null then
            l_location_code := null;
        elsif l_location_code is null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30)
                  into l_location_code
                  from branch_depo
                 where id = l_location_id;
            exception when no_data_found then null;
            end;
        end if;

        if l_department_id is null then
            l_department_cd := null;
        elsif l_department_cd is null then
            begin
                select substr(trim(dept_name), 1, 200)
                  into l_department_cd
                  from departments
                 where id = l_department_id;
            exception when no_data_found then null;
            end;
        end if;

        savepoint sp_df_save_role_asg;

        if l_asg_id is null then
            insert into df_role_assignment (
                role_id,
                emp_id,
                company_id,
                company_code,
                unit_id,
                unit_code,
                location_id,
                location_code,
                department_id,
                department_code,
                priority_no,
                effective_from,
                effective_to,
                active_yn,
                created_by
            ) values (
                l_role_id,
                l_emp_id,
                l_company_id,
                l_company_code,
                l_unit_id,
                l_unit_code,
                l_location_id,
                l_location_code,
                l_department_id,
                l_department_cd,
                l_priority_no,
                l_eff_from,
                l_eff_to,
                l_active_yn,
                l_actor
            ) returning assignment_id into l_asg_id;
        else
            update df_role_assignment
               set role_id         = l_role_id,
                   emp_id          = l_emp_id,
                   company_id      = l_company_id,
                   company_code    = l_company_code,
                   unit_id         = l_unit_id,
                   unit_code       = l_unit_code,
                   location_id     = l_location_id,
                   location_code   = l_location_code,
                   department_id   = l_department_id,
                   department_code = l_department_cd,
                   priority_no     = l_priority_no,
                   effective_from  = l_eff_from,
                   effective_to    = l_eff_to,
                   active_yn       = l_active_yn
             where assignment_id = l_asg_id;

            if sql%rowcount = 0 then
                raise_application_error(-20630, 'Role assignment not found: ' || l_asg_id);
            end if;
        end if;

        validate_role_assignment(l_asg_id);
        p_assignment_id := l_asg_id;
    exception
        when others then
            rollback to sp_df_save_role_asg;
            raise;
    end save_role_assignment_json;

    -- -------------------------------------------------------------------------
    -- Activate / Deactivate Role Assignment
    -- -------------------------------------------------------------------------
    procedure toggle_assignment_active(
        p_assignment_id in number,
        p_target_yn     in varchar2
    ) is
        l_target varchar2(1) := upper(trim(p_target_yn));
    begin
        if l_target not in ('Y', 'N') then
            raise_application_error(-20626, 'Target Active flag must be Y or N.');
        end if;

        savepoint sp_df_toggle_role_asg;

        update df_role_assignment
           set active_yn = l_target
         where assignment_id = p_assignment_id;

        if sql%rowcount = 0 then
            raise_application_error(-20630, 'Role assignment not found: ' || p_assignment_id);
        end if;

        validate_role_assignment(p_assignment_id);
    exception
        when others then
            rollback to sp_df_toggle_role_asg;
            raise;
    end toggle_assignment_active;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Role Assignment (Only When No Route Transactions Used It)
    -- -------------------------------------------------------------------------
    procedure delete_role_assignment(
        p_assignment_id in number,
        p_emp_id        in number default null
    ) is
        l_ra      df_role_assignment%rowtype;
        l_tx_cnt  number;
        l_started boolean := false;
    begin
        savepoint sp_df_del_role_asg;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete role assignments');
        l_started := true;

        begin
            select *
              into l_ra
              from df_role_assignment
             where assignment_id = p_assignment_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20630, 'Role assignment not found: ' || p_assignment_id);
        end;

        select count(*)
          into l_tx_cnt
          from df_document_route dr
          join df_document d on d.document_id = dr.document_id
          left join employees ce on ce.id = d.creator_emp_id
         where dr.assigned_role_id = l_ra.role_id
           and (dr.assigned_emp_id = l_ra.emp_id or dr.delegated_from_emp_id = l_ra.emp_id)
           and (l_ra.company_id is null or l_ra.company_id = nvl(d.company_id, ce.com_id))
           and (l_ra.unit_id is null or l_ra.unit_id = nvl(d.unit_id, ce.branch_id))
           and (l_ra.location_id is null or l_ra.location_id = nvl(d.location_id, ce.loc_id))
           and (l_ra.department_id is null or l_ra.department_id = d.department_id or l_ra.department_id = ce.dept_id);

        if l_tx_cnt > 0 then
            raise_application_error(-20640,
                'Cannot delete role assignment because ' || l_tx_cnt ||
                ' document route transaction(s) have already used this assignment. Deactivate or end-date it instead.');
        end if;

        delete from df_role_assignment where assignment_id = p_assignment_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_df_del_role_asg;
            raise;
    end delete_role_assignment;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Delegation (Only When No Route Used This Delegation)
    -- -------------------------------------------------------------------------
    procedure delete_delegation(
        p_delegation_id in number,
        p_emp_id        in number default null
    ) is
        l_dl      df_delegation%rowtype;
        l_tx_cnt  number;
        l_started boolean := false;
    begin
        savepoint sp_df_del_delegation;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete delegations');
        l_started := true;

        begin
            select *
              into l_dl
              from df_delegation
             where delegation_id = p_delegation_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20641, 'Delegation not found: ' || p_delegation_id);
        end;

        select count(*)
          into l_tx_cnt
          from df_document_route dr
         where dr.delegated_from_emp_id = l_dl.from_emp_id
           and dr.assigned_emp_id = l_dl.to_emp_id
           and (l_dl.role_id is null or dr.assigned_role_id = l_dl.role_id);

        if l_tx_cnt > 0 then
            raise_application_error(-20642,
                'Cannot delete delegation because ' || l_tx_cnt ||
                ' document route transaction(s) were delegated through it. Deactivate it instead.');
        end if;

        delete from df_delegation where delegation_id = p_delegation_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_df_del_delegation;
            raise;
    end delete_delegation;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete App User Alias (Only When No Document/History Used It)
    -- -------------------------------------------------------------------------
    procedure delete_app_user(
        p_app_user_id in number,
        p_emp_id      in number default null
    ) is
        l_au      df_app_user%rowtype;
        l_tx_cnt  number;
        l_started boolean := false;
    begin
        savepoint sp_df_del_app_user;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete app user mappings');
        l_started := true;

        begin
            select *
              into l_au
              from df_app_user
             where app_user_id = p_app_user_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20643, 'App user mapping not found: ' || p_app_user_id);
        end;

        select (select count(*) from df_document where upper(created_by) = upper(l_au.app_username)) +
               (select count(*) from df_action_history where upper(app_user) = upper(l_au.app_username))
          into l_tx_cnt
          from dual;

        if l_tx_cnt > 0 then
            raise_application_error(-20644,
                'Cannot delete app user mapping "' || l_au.app_username || '" because ' || l_tx_cnt ||
                ' document or history transaction(s) reference this username. Deactivate it instead.');
        end if;

        delete from df_app_user where app_user_id = p_app_user_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_df_del_app_user;
            raise;
    end delete_app_user;

end pkg_df_role_api;
/

-- =============================================================================
-- BEGIN: 21_super_admin_delete_guards.sql
-- =============================================================================
-- =============================================================================
-- Database-Level Super Admin Delete Guards Across ALL DF_* Tables
-- Policy enforced on every DF_* table (even for direct SQL / APEX Form / IG):
--   1. Only Super Admin (active EMPLOYEES.USER_GRP = 1 / USER_GROUP 'Super Admin')
--      may physically DELETE any DF_* record.
--   2. Deletion is permitted ONLY when NO transaction has happened on that record.
--   3. Submitted/routed/audited records (DF_DOCUMENT_ROUTE, DF_TASK,
--      DF_DOCUMENT_VERSION, DF_DISTRIBUTION, non-draft DF_DOCUMENT and
--      DF_ACTION_HISTORY) remain permanently non-deletable.
--
-- Safe for Oracle 19c / APEX 21.2 SQL Workshop, SQLcl, and SQL*Plus.
-- Rerunnable / idempotent (CREATE OR REPLACE only).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. DF_DOCUMENT_TYPE
-- -----------------------------------------------------------------------------
create or replace trigger df_document_type_bd
before delete on df_document_type
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete document types');

    select count(*) into l_cnt from df_document where type_id = :old.type_id;
    if l_cnt > 0 then
        raise_application_error(-20535,
            'Cannot delete Document Type "' || :old.type_code || '" because ' || l_cnt ||
            ' document transaction(s) exist. Deactivate it instead.');
    end if;

    select count(*) into l_cnt from df_workflow where type_id = :old.type_id;
    if l_cnt > 0 then
        raise_application_error(-20536,
            'Cannot delete Document Type "' || :old.type_code || '" because ' || l_cnt ||
            ' workflow(s) reference it. Delete unused workflows first.');
    end if;

    select count(*) into l_cnt
      from df_number_format
     where type_id = :old.type_id
       and (nvl(last_number, 0) > 0 or last_period is not null);
    if l_cnt > 0 then
        raise_application_error(-20537,
            'Cannot delete Document Type "' || :old.type_code || '" because document serial numbers have already been issued.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 2. DF_NUMBER_FORMAT
-- -----------------------------------------------------------------------------
create or replace trigger df_number_format_bd
before delete on df_number_format
for each row
begin
    pkg_df_security.assert_super_admin(p_action => 'delete number formats');

    if nvl(:old.last_number, 0) > 0 or :old.last_period is not null then
        raise_application_error(-20538,
            'Cannot delete Number Format because serial numbers have already been issued (Last #' ||
            nvl(:old.last_number, 0) || ', period ' || nvl(:old.last_period, '-') || '). Deactivate it instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 3. DF_ITEM
-- -----------------------------------------------------------------------------
create or replace trigger df_item_bd
before delete on df_item
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete items');

    select (select count(*) from df_purchase where primary_item_id = :old.item_id) +
           (select count(*) from df_purchase_item where item_id = :old.item_id)
      into l_cnt
      from dual;
    if l_cnt > 0 then
        raise_application_error(-20445,
            'Cannot delete item "' || :old.item_code || '" because ' || l_cnt ||
            ' procurement transaction(s) reference it. Deactivate it instead.');
    end if;

    select count(*) into l_cnt from df_approval_rule where item_id = :old.item_id;
    if l_cnt > 0 then
        raise_application_error(-20446,
            'Cannot delete item "' || :old.item_code || '" because ' || l_cnt ||
            ' approval policy rule(s) reference it.');
    end if;

    select count(*) into l_cnt
      from df_workflow_condition
     where field_name = 'ITEM_ID'
       and (value1 = to_char(:old.item_id)
         or value2 = to_char(:old.item_id)
         or instr(',' || replace(value1, ' ', '') || ',', ',' || to_char(:old.item_id) || ',') > 0);
    if l_cnt > 0 then
        raise_application_error(-20447,
            'Cannot delete item "' || :old.item_code || '" because ' || l_cnt ||
            ' workflow step condition(s) reference it.');
    end if;

    select count(*) into l_cnt from df_item_expert where item_id = :old.item_id;
    if l_cnt > 0 then
        raise_application_error(-20448,
            'Cannot delete item "' || :old.item_code || '" because ' || l_cnt ||
            ' item expert assignment(s) exist. Delete unused expert assignments first.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 4. DF_ITEM_EXPERT
-- -----------------------------------------------------------------------------
create or replace trigger df_item_expert_bd
before delete on df_item_expert
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete item expert assignments');

    select count(*)
      into l_cnt
      from df_document_route dr
      join df_document d on d.document_id = dr.document_id
      join df_purchase p on p.document_id = d.document_id
     where p.primary_item_id = :old.item_id
       and (dr.assigned_emp_id = :old.emp_id or dr.delegated_from_emp_id = :old.emp_id)
       and (:old.company_id is null or :old.company_id = d.company_id)
       and (:old.unit_id is null or :old.unit_id = d.unit_id)
       and (:old.location_id is null or :old.location_id = d.location_id);

    if l_cnt > 0 then
        raise_application_error(-20449,
            'Cannot delete item expert assignment because ' || l_cnt ||
            ' document route transaction(s) have already used this expert. Deactivate it instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 5. DF_ROLE
-- -----------------------------------------------------------------------------
create or replace trigger df_role_bd
before delete on df_role
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete workflow roles');

    if upper(:old.role_code) in ('DEPT_HEAD', 'CONCERNED_ED') then
        raise_application_error(-20635,
            'System role "' || :old.role_code || '" cannot be deleted.');
    end if;

    select count(*) into l_cnt from df_document_route where assigned_role_id = :old.role_id;
    if l_cnt > 0 then
        raise_application_error(-20636,
            'Cannot delete role "' || :old.role_code || '" because ' || l_cnt ||
            ' document route transaction(s) reference it. Deactivate it instead.');
    end if;

    select count(*) into l_cnt from df_role_assignment where role_id = :old.role_id;
    if l_cnt > 0 then
        raise_application_error(-20637,
            'Cannot delete role "' || :old.role_code || '" because ' || l_cnt ||
            ' role assignment(s) exist. Delete unused assignments first.');
    end if;

    select count(*) into l_cnt from df_delegation where role_id = :old.role_id;
    if l_cnt > 0 then
        raise_application_error(-20638,
            'Cannot delete role "' || :old.role_code || '" because ' || l_cnt ||
            ' delegation(s) reference it.');
    end if;

    select (select count(*) from df_workflow_step
             where actor_type = 'ROLE' and upper(actor_id) = upper(:old.role_code)) +
           (select count(*) from df_approval_rule_step
             where actor_type = 'ROLE' and upper(actor_id) = upper(:old.role_code))
      into l_cnt
      from dual;
    if l_cnt > 0 then
        raise_application_error(-20639,
            'Cannot delete role "' || :old.role_code || '" because ' || l_cnt ||
            ' workflow or approval policy step(s) reference it.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 6. DF_ROLE_ASSIGNMENT
-- -----------------------------------------------------------------------------
create or replace trigger df_role_assignment_bd
before delete on df_role_assignment
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete role assignments');

    select count(*)
      into l_cnt
      from df_document_route dr
      join df_document d on d.document_id = dr.document_id
      left join employees ce on ce.id = d.creator_emp_id
     where dr.assigned_role_id = :old.role_id
       and (dr.assigned_emp_id = :old.emp_id or dr.delegated_from_emp_id = :old.emp_id)
       and (:old.company_id is null or :old.company_id = nvl(d.company_id, ce.com_id))
       and (:old.unit_id is null or :old.unit_id = nvl(d.unit_id, ce.branch_id))
       and (:old.location_id is null or :old.location_id = nvl(d.location_id, ce.loc_id))
       and (:old.department_id is null or :old.department_id = d.department_id or :old.department_id = ce.dept_id);

    if l_cnt > 0 then
        raise_application_error(-20640,
            'Cannot delete role assignment because ' || l_cnt ||
            ' document route transaction(s) have already used this assignment. Deactivate or end-date it instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 7. DF_DELEGATION
-- -----------------------------------------------------------------------------
create or replace trigger df_delegation_bd
before delete on df_delegation
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete delegations');

    select count(*)
      into l_cnt
      from df_document_route dr
     where dr.delegated_from_emp_id = :old.from_emp_id
       and dr.assigned_emp_id = :old.to_emp_id
       and (:old.role_id is null or dr.assigned_role_id = :old.role_id);

    if l_cnt > 0 then
        raise_application_error(-20642,
            'Cannot delete delegation because ' || l_cnt ||
            ' document route transaction(s) were delegated through it. Deactivate it instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 8. DF_APP_USER
-- -----------------------------------------------------------------------------
create or replace trigger df_app_user_bd
before delete on df_app_user
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete app user mappings');

    select (select count(*) from df_document where upper(created_by) = upper(:old.app_username)) +
           (select count(*) from df_action_history where upper(app_user) = upper(:old.app_username))
      into l_cnt
      from dual;

    if l_cnt > 0 then
        raise_application_error(-20644,
            'Cannot delete app user mapping "' || :old.app_username || '" because ' || l_cnt ||
            ' document or history transaction(s) reference this username. Deactivate it instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 9. DF_WORKFLOW
-- -----------------------------------------------------------------------------
create or replace trigger df_workflow_bd
before delete on df_workflow
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete workflows');

    select count(*) into l_cnt from df_document where workflow_id = :old.workflow_id;
    if l_cnt > 0 then
        raise_application_error(-20261,
            'Cannot delete workflow "' || :old.workflow_code || ' v' || :old.version_no ||
            '" because ' || l_cnt || ' document transaction(s) reference it. Deactivate it instead.');
    end if;

    select count(*)
      into l_cnt
      from df_document_route dr
      join df_workflow_step s on s.step_id = dr.source_id
     where dr.source_type = 'WORKFLOW_STEP'
       and s.workflow_id = :old.workflow_id;
    if l_cnt > 0 then
        raise_application_error(-20262,
            'Cannot delete workflow "' || :old.workflow_code || ' v' || :old.version_no ||
            '" because ' || l_cnt || ' document route transaction(s) reference its steps.');
    end if;

    select count(*) into l_cnt from df_approval_rule where workflow_id = :old.workflow_id;
    if l_cnt > 0 then
        raise_application_error(-20263,
            'Cannot delete workflow "' || :old.workflow_code || ' v' || :old.version_no ||
            '" because ' || l_cnt || ' approval policy rule(s) are linked to it.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 10. DF_WORKFLOW_STEP
-- -----------------------------------------------------------------------------
create or replace trigger df_workflow_step_bd
before delete on df_workflow_step
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete workflow steps');

    select count(*)
      into l_cnt
      from df_document_route dr
     where dr.source_type = 'WORKFLOW_STEP'
       and dr.source_id = :old.step_id;

    if l_cnt > 0 then
        raise_application_error(-20329,
            'Cannot delete workflow step "' || :old.step_name || '" because ' || l_cnt ||
            ' document route transaction(s) reference it. Deactivate it instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 11. DF_WORKFLOW_CONDITION
-- -----------------------------------------------------------------------------
create or replace trigger df_workflow_condition_bd
before delete on df_workflow_condition
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete workflow step conditions');

    select count(*)
      into l_cnt
      from df_document_route dr
     where dr.source_type = 'WORKFLOW_STEP'
       and dr.source_id = :old.step_id;

    if l_cnt > 0 then
        raise_application_error(-20328,
            'Cannot delete workflow condition because ' || l_cnt ||
            ' document route transaction(s) reference its step. Deactivate the condition instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 12. DF_APPROVAL_RULE
-- -----------------------------------------------------------------------------
create or replace trigger df_approval_rule_bd
before delete on df_approval_rule
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete approval policies');

    select count(*)
      into l_cnt
      from df_document_route dr
      join df_approval_rule_step s on s.rule_step_id = dr.source_id
     where dr.source_type = 'APPROVAL_RULE'
       and s.rule_id = :old.rule_id;

    if l_cnt > 0 then
        raise_application_error(-20125,
            'Cannot delete approval policy "' || :old.rule_name || '" because ' || l_cnt ||
            ' document route transaction(s) reference its steps. Deactivate it instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 13. DF_APPROVAL_RULE_STEP
-- -----------------------------------------------------------------------------
create or replace trigger df_approval_rule_step_bd
before delete on df_approval_rule_step
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete approval policy steps');

    select count(*)
      into l_cnt
      from df_document_route dr
     where dr.source_type = 'APPROVAL_RULE'
       and dr.source_id = :old.rule_step_id;

    if l_cnt > 0 then
        raise_application_error(-20127,
            'Cannot delete approval step "' || :old.step_name || '" because ' || l_cnt ||
            ' document route transaction(s) reference it. Set it Inactive instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 14. DF_DOCUMENT (replaces 02_triggers.sql trigger to allow Super Admin
--     deletion ONLY for unsubmitted DRAFT documents via PKG_DF_DOCUMENT.DELETE_DOCUMENT)
-- -----------------------------------------------------------------------------
create or replace trigger df_document_no_delete
before delete on df_document
for each row
declare
    l_cnt number;
begin
    if pkg_df_security.is_authorized_draft_delete <> 'Y' then
        raise_application_error(-20091,
            'Documents cannot be deleted directly. Only Super Admin may delete an unsubmitted DRAFT document via PKG_DF_DOCUMENT.DELETE_DOCUMENT; otherwise use CANCELLED status.');
    end if;

    if :old.current_status <> 'DRAFT'
       or :old.document_no is not null
       or :old.submitted_at is not null
       or :old.approved_at is not null
       or :old.closed_at is not null
       or :old.current_route_id is not null then
        raise_application_error(-20086,
            'Cannot delete document #' || :old.document_id ||
            ' because workflow transaction(s) have already occurred. Use CANCELLED status.');
    end if;

    select (select count(*) from df_document_route where document_id = :old.document_id) +
           (select count(*) from df_task where document_id = :old.document_id) +
           (select count(*) from df_document_version where document_id = :old.document_id) +
           (select count(*) from df_distribution where document_id = :old.document_id)
      into l_cnt
      from dual;

    if l_cnt > 0 then
        raise_application_error(-20086,
            'Cannot delete document #' || :old.document_id ||
            ' because route, task, version, or distribution records exist.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 15. DF_ACTION_HISTORY (remains strictly immutable; allows deleting ONLY
--     CREATED/UPDATED rows of an unsubmitted DRAFT inside PKG_DF_DOCUMENT.DELETE_DOCUMENT)
-- -----------------------------------------------------------------------------
create or replace trigger df_action_history_immutable
before update or delete on df_action_history
for each row
declare
    l_status df_document.current_status%type;
    l_doc_no df_document.document_no%type;
    l_sub_at df_document.submitted_at%type;
begin
    if updating then
        raise_application_error(-20090,
            'DF_ACTION_HISTORY is immutable; UPDATE is not allowed.');
    end if;

    if pkg_df_security.is_authorized_draft_delete <> 'Y' then
        raise_application_error(-20090,
            'DF_ACTION_HISTORY is immutable; DELETE is not allowed.');
    end if;

    if upper(:old.action_type) not in ('CREATED', 'UPDATED') then
        raise_application_error(-20090,
            'DF_ACTION_HISTORY cannot be deleted once workflow transactions exist.');
    end if;

    select current_status, document_no, submitted_at
      into l_status, l_doc_no, l_sub_at
      from df_document
     where document_id = :old.document_id;

    if l_status <> 'DRAFT' or l_doc_no is not null or l_sub_at is not null then
        raise_application_error(-20090,
            'DF_ACTION_HISTORY cannot be deleted for submitted documents.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 16. DF_PURCHASE (Super Admin only, unsubmitted DRAFT document only)
-- -----------------------------------------------------------------------------
create or replace trigger df_purchase_bd
before delete on df_purchase
for each row
declare
    l_status df_document.current_status%type;
    l_doc_no df_document.document_no%type;
    l_sub_at df_document.submitted_at%type;
    l_cnt    number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete purchase details');

    select current_status, document_no, submitted_at
      into l_status, l_doc_no, l_sub_at
      from df_document
     where document_id = :old.document_id;

    select (select count(*) from df_document_route where document_id = :old.document_id) +
           (select count(*) from df_task where document_id = :old.document_id)
      into l_cnt
      from dual;

    if l_status <> 'DRAFT' or l_doc_no is not null or l_sub_at is not null or l_cnt > 0 then
        raise_application_error(-20086,
            'Cannot delete purchase details because workflow transaction(s) have already occurred on document #' ||
            :old.document_id || '.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 17. DF_PURCHASE_ITEM (Super Admin only, unsubmitted DRAFT document only)
-- -----------------------------------------------------------------------------
create or replace trigger df_purchase_item_bd
before delete on df_purchase_item
for each row
declare
    l_status df_document.current_status%type;
    l_doc_no df_document.document_no%type;
    l_sub_at df_document.submitted_at%type;
    l_cnt    number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete purchase line items');

    select current_status, document_no, submitted_at
      into l_status, l_doc_no, l_sub_at
      from df_document
     where document_id = :old.document_id;

    select (select count(*) from df_document_route where document_id = :old.document_id) +
           (select count(*) from df_task where document_id = :old.document_id)
      into l_cnt
      from dual;

    if l_status <> 'DRAFT' or l_doc_no is not null or l_sub_at is not null or l_cnt > 0 then
        raise_application_error(-20086,
            'Cannot delete purchase line item because workflow transaction(s) have already occurred on document #' ||
            :old.document_id || '.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 18. DF_DOCUMENT_ATTACHMENT (Super Admin only, unsubmitted DRAFT document only)
-- -----------------------------------------------------------------------------
create or replace trigger df_document_attachment_bd
before delete on df_document_attachment
for each row
declare
    l_status df_document.current_status%type;
    l_doc_no df_document.document_no%type;
    l_sub_at df_document.submitted_at%type;
    l_cnt    number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete document attachments');

    select current_status, document_no, submitted_at
      into l_status, l_doc_no, l_sub_at
      from df_document
     where document_id = :old.document_id;

    select (select count(*) from df_document_route where document_id = :old.document_id) +
           (select count(*) from df_task where document_id = :old.document_id)
      into l_cnt
      from dual;

    if l_status <> 'DRAFT' or l_doc_no is not null or l_sub_at is not null or l_cnt > 0 then
        raise_application_error(-20086,
            'Cannot delete attachment because workflow transaction(s) have already occurred on document #' ||
            :old.document_id || '.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 19. DF_DOCUMENT_VERSION (always non-deletable: versions exist only post-submit)
-- -----------------------------------------------------------------------------
create or replace trigger df_document_version_bd
before delete on df_document_version
begin
    raise_application_error(-20094,
        'Document version snapshots cannot be deleted because submission transactions have already occurred.');
end;
/

-- -----------------------------------------------------------------------------
-- 20. DF_DISTRIBUTION (always non-deletable: distributions occur only post-approval)
-- -----------------------------------------------------------------------------
create or replace trigger df_distribution_bd
before delete on df_distribution
begin
    raise_application_error(-20095,
        'Document distribution records cannot be deleted once sent.');
end;
/

-- =============================================================================
-- BEGIN: 12_validate_install.sql
-- =============================================================================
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

