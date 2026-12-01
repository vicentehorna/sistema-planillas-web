/*
    Actualiza datos laborales del trabajador (PR_Employee).
    Fechas: VARCHAR(10) YYYY-MM-DD o vacío → NULL.
    @modo_reingreso = 'Y': limpia cese, Status='N', EntryDate inmutable y valida nueva ReEntryDate.
    Además realinea PR_Vacation al MD de reingreso (sp_pr_actualizar_vacaciones) y crea periodos faltantes.
    Si cambia DiasVacaciones (sin reingreso), también ejecuta sp_pr_actualizar_vacaciones
    para sincronizar Days/AcquiredDays de todos los periodos.

    Sincroniza REM_BASICA permanente (PR_EmployeeConcept) cuando cambia @sueldo
    (actualiza valor o crea asignación si no existe; omite Construcción Civil).
    Sincroniza FLAG_ASIG_FAM permanente con @flagasigfamiliar (Y=asegura, N=elimina).
*/
CREATE OR ALTER PROCEDURE [dbo].[sp_pr_actualizar_datoslaborales_trabajador_web]
    @cia                VARCHAR(10),
    @person             VARCHAR(20),
    @employeetype       VARCHAR(20) = NULL,
    @employeecategory   VARCHAR(20) = NULL,
    @entrydate          VARCHAR(10) = '',
    @reentrydate        VARCHAR(10) = '',
    @ceasedate          VARCHAR(10) = '',
    @ceasereason        VARCHAR(30) = NULL,
    @contractmodality   VARCHAR(20) = NULL,
    @ocupation          VARCHAR(20) = NULL,
    @specialstatus      VARCHAR(20) = NULL,
    @position           VARCHAR(20) = NULL,
    @costcenter         VARCHAR(20) = NULL,
    @payrolltype        VARCHAR(20) = NULL,
    @accountprofile     VARCHAR(20) = NULL,
    @sueldo             VARCHAR(20) = NULL,
    @flagasigfamiliar   VARCHAR(1) = 'N',
    @diasvacaciones     VARCHAR(10) = NULL,
    @workingdaystype    VARCHAR(1) = 'S',
    @status             VARCHAR(1) = 'N',
    @xlastuser          VARCHAR(20) = NULL,
    @modo_reingreso     VARCHAR(1)  = 'N'
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (
        SELECT 1 FROM pr_employee
        WHERE company = @cia AND person = @person
    )
    BEGIN
        RAISERROR('Trabajador no encontrado para la compañía indicada.', 16, 1);
        RETURN;
    END

    IF RTRIM(ISNULL(@flagasigfamiliar, '')) NOT IN ('Y', 'N') SET @flagasigfamiliar = 'N';
    SET @status = UPPER(LTRIM(RTRIM(ISNULL(@status, 'N'))));
    IF @status NOT IN ('Y', 'N') SET @status = 'N';
    SET @modo_reingreso = UPPER(LTRIM(RTRIM(ISNULL(@modo_reingreso, 'N'))));
    IF @modo_reingreso NOT IN ('Y', 'N') SET @modo_reingreso = 'N';
    SET @workingdaystype = UPPER(LTRIM(RTRIM(ISNULL(@workingdaystype, 'S'))));
    IF @workingdaystype NOT IN ('S', 'R') SET @workingdaystype = 'S';

    DECLARE @fecha_ingreso DATETIME = NULL;
    DECLARE @fecha_reingreso DATETIME = NULL;
    DECLARE @fecha_cese DATETIME = NULL;
    DECLARE @rembasica NUMERIC(18, 4) = NULL;
    DECLARE @costcentername VARCHAR(20) = NULL;
    DECLARE @entry_actual DATETIME = NULL;
    DECLARE @reentry_actual DATETIME = NULL;
    DECLARE @cese_actual DATETIME = NULL;
    DECLARE @fecha_efectiva_anterior DATE = NULL;
    DECLARE @dias_vac INT = NULL;

    SELECT
        @entry_actual = e.EntryDate,
        @reentry_actual = e.ReEntryDate,
        @cese_actual = e.CeaseDate
    FROM pr_employee e
    WHERE e.Company = @cia
      AND e.Person = @person;

    IF @modo_reingreso = 'Y'
    BEGIN
        IF @cese_actual IS NULL
        BEGIN
            RAISERROR('Solo se puede registrar reingreso de un trabajador cesado.', 16, 1);
            RETURN;
        END

        -- En reingreso la fecha de ingreso original no cambia.
        SET @fecha_ingreso = @entry_actual;
        SET @fecha_cese = NULL;
        SET @ceasereason = NULL;

        IF RTRIM(ISNULL(@reentrydate, '')) = '' OR ISDATE(@reentrydate) = 0
        BEGIN
            RAISERROR('Indique la fecha de reingreso.', 16, 1);
            RETURN;
        END

        SET @fecha_reingreso = CONVERT(DATETIME, @reentrydate, 120);
        SET @fecha_efectiva_anterior = CONVERT(DATE, ISNULL(@reentry_actual, @entry_actual));

        IF @fecha_efectiva_anterior IS NOT NULL
           AND CONVERT(DATE, @fecha_reingreso) <= @fecha_efectiva_anterior
        BEGIN
            RAISERROR('La fecha de reingreso debe ser posterior a la fecha de ingreso/reingreso anterior.', 16, 1);
            RETURN;
        END

        IF CONVERT(DATE, @fecha_reingreso) <= CONVERT(DATE, @cese_actual)
        BEGIN
            RAISERROR('La fecha de reingreso debe ser posterior a la fecha de cese.', 16, 1);
            RETURN;
        END
    END
    ELSE
    BEGIN
        IF RTRIM(ISNULL(@entrydate, '')) <> '' AND ISDATE(@entrydate) = 1
            SET @fecha_ingreso = CONVERT(DATETIME, @entrydate, 120);

        IF RTRIM(ISNULL(@reentrydate, '')) <> '' AND ISDATE(@reentrydate) = 1
            SET @fecha_reingreso = CONVERT(DATETIME, @reentrydate, 120);

        IF RTRIM(ISNULL(@ceasedate, '')) <> '' AND ISDATE(@ceasedate) = 1
            SET @fecha_cese = CONVERT(DATETIME, @ceasedate, 120);

        IF RTRIM(ISNULL(@ceasedate, '')) <> '' AND @fecha_cese IS NULL
        BEGIN
            RAISERROR('La fecha de cese indicada no es válida.', 16, 1);
            RETURN;
        END

        IF @fecha_cese IS NOT NULL AND NULLIF(LTRIM(RTRIM(ISNULL(@ceasereason, ''))), '') IS NULL
        BEGIN
            RAISERROR('Indique el motivo de cese cuando registra una fecha de cese.', 16, 1);
            RETURN;
        END
    END

    IF RTRIM(ISNULL(@sueldo, '')) <> ''
    BEGIN
        BEGIN TRY
            SET @rembasica = CONVERT(NUMERIC(18, 4), REPLACE(@sueldo, ',', ''));
        END TRY
        BEGIN CATCH
            SET @rembasica = NULL;
        END CATCH
        IF @rembasica IS NULL
        BEGIN
            RAISERROR('El sueldo indicado no es un valor numérico válido.', 16, 1);
            RETURN;
        END
    END

    IF RTRIM(ISNULL(@diasvacaciones, '')) <> ''
    BEGIN
        BEGIN TRY
            SET @dias_vac = CONVERT(INT, REPLACE(@diasvacaciones, ',', ''));
        END TRY
        BEGIN CATCH
            SET @dias_vac = NULL;
        END CATCH
        IF @dias_vac IS NULL OR @dias_vac < 0 OR @dias_vac > 365
        BEGIN
            RAISERROR('Los días de vacaciones deben ser un entero entre 0 y 365.', 16, 1);
            RETURN;
        END
    END
    ELSE
    BEGIN
        /* Si no envían valor, hereda del tipo de planilla (o 30). */
        SELECT @dias_vac = ISNULL(pt.DiasVacaciones, 30)
        FROM PR_PayRollType pt (NOLOCK)
        WHERE pt.Company = @cia
          AND pt.PayRollType = NULLIF(LTRIM(RTRIM(@payrolltype)), '');
        IF @dias_vac IS NULL OR @dias_vac <= 0
            SET @dias_vac = 30;
    END

    IF NULLIF(LTRIM(RTRIM(ISNULL(@costcenter, ''))), '') IS NOT NULL
    BEGIN
        SELECT TOP 1 @costcentername = LTRIM(RTRIM(ISNULL(cc.Name, '')))
        FROM AC_CostCenter cc (NOLOCK)
        WHERE cc.Company = @cia
          AND cc.CostCenter = LTRIM(RTRIM(@costcenter));
    END

    UPDATE pr_employee
    SET
        employeetype = NULLIF(LTRIM(RTRIM(@employeetype)), ''),
        employeecategory = NULLIF(LTRIM(RTRIM(@employeecategory)), ''),
        entrydate = @fecha_ingreso,
        reentrydate = @fecha_reingreso,
        ceasedate = @fecha_cese,
        ceasereason = CASE
            WHEN @fecha_cese IS NULL THEN NULL
            ELSE NULLIF(LTRIM(RTRIM(@ceasereason)), '')
        END,
        Status = CASE
            WHEN @modo_reingreso = 'Y' THEN 'N'
            ELSE @status
        END,
        /* hm_ultra: todo reingreso con EsSalud Vida. */
        FlagEssaludVida = CASE
            WHEN @modo_reingreso = 'Y' AND LOWER(DB_NAME()) = 'hm_ultra' THEN 'Y'
            ELSE FlagEssaludVida
        END,
        contractmodality = NULLIF(LTRIM(RTRIM(@contractmodality)), ''),
        ocupation = NULLIF(LTRIM(RTRIM(@ocupation)), ''),
        specialstatus = NULLIF(LTRIM(RTRIM(@specialstatus)), ''),
        position = NULLIF(LTRIM(RTRIM(@position)), ''),
        costcenter = NULLIF(LTRIM(RTRIM(@costcenter)), ''),
        costcentername = CASE
            WHEN NULLIF(LTRIM(RTRIM(@costcenter)), '') IS NULL THEN NULL
            ELSE NULLIF(@costcentername, '')
        END,
        payrolltype = NULLIF(LTRIM(RTRIM(@payrolltype)), ''),
        accountprofile = NULLIF(LTRIM(RTRIM(@accountprofile)), ''),
        rembasica = CASE WHEN @rembasica IS NULL THEN rembasica ELSE @rembasica END,
        salary = CASE WHEN @rembasica IS NULL THEN salary ELSE @rembasica END,
        flagasigfamiliar = @flagasigfamiliar,
        DiasVacaciones = @dias_vac,
        WorkingDaysType = @workingdaystype,
        xlastdate = GETDATE(),
        xlastuser = NULLIF(LTRIM(RTRIM(@xlastuser)), '')
    WHERE company = @cia
      AND person = @person;

    /* Sincroniza REM_BASICA permanente con el sueldo de ficha */
    IF @rembasica IS NOT NULL AND @rembasica > 0
    BEGIN
        DECLARE @concept_rembasica VARCHAR(20) = NULL;
        DECLARE @payroll_rem VARCHAR(20) = NULL;
        DECLARE @cc_rem VARCHAR(20) = '';
        DECLARE @ccname_rem VARCHAR(20) = '';
        DECLARE @rep_rem VARCHAR(20) = 'LIMA';
        DECLARE @period_rem VARCHAR(10) = NULL;
        DECLARE @entry_rem DATETIME = NULL;
        DECLARE @es_construccion CHAR(1) = 'N';
        DECLARE @employeetype_rem VARCHAR(20) = NULL;

        SELECT
            @payroll_rem = e.PayRollType,
            @cc_rem = ISNULL(e.CostCenter, ''),
            @ccname_rem = ISNULL(e.Costcentername, ISNULL(e.CostCenter, '')),
            @entry_rem = ISNULL(e.ReEntryDate, e.EntryDate),
            @employeetype_rem = e.EmployeeType
        FROM PR_Employee e (NOLOCK)
        WHERE e.Company = @cia AND e.Person = @person;

        SELECT TOP 1 @rep_rem = ISNULL(NULLIF(LTRIM(RTRIM(p.ReplicationUnit)), ''), 'LIMA')
        FROM SY_Person p (NOLOCK)
        WHERE p.Person = @person;

        IF EXISTS (
            SELECT 1 FROM PR_EmployeeType et (NOLOCK)
            WHERE et.EmployeeType = @employeetype_rem
              AND (
                    et.PDT = '27'
                 OR UPPER(LTRIM(RTRIM(ISNULL(et.Description, '')))) LIKE '%CONSTRUCCION%'
              )
        )
            SET @es_construccion = 'Y';

        IF @es_construccion = 'N' AND EXISTS (
            SELECT 1 FROM PR_PayRollType pt (NOLOCK)
            WHERE pt.PayRollType = @payroll_rem
              AND (
                    UPPER(LTRIM(RTRIM(ISNULL(pt.Description, '')))) LIKE '%CONSTRUCCION%'
                 OR UPPER(LTRIM(RTRIM(ISNULL(pt.ShortName, '')))) LIKE '%CONSTRUCCION%'
              )
        )
            SET @es_construccion = 'Y';

        IF @es_construccion = 'N' AND @payroll_rem IS NOT NULL
        BEGIN
            SELECT TOP 1 @concept_rembasica = c.Concept
            FROM PR_Concept c (NOLOCK)
            WHERE c.Company = @cia
              AND c.Status = 'A'
              AND LTRIM(RTRIM(ISNULL(c.FormulaCode, ''))) = 'REM_BASICA'
            ORDER BY c.Concept;

            IF @concept_rembasica IS NOT NULL
            BEGIN
                IF EXISTS (
                    SELECT 1
                    FROM PR_EmployeeConcept ec (NOLOCK)
                    WHERE ec.Company = @cia
                      AND ec.Person = @person
                      AND ec.Concept = @concept_rembasica
                      AND ec.PayRollType = @payroll_rem
                      AND ec.FlagFrecuencyType = 'P'
                      AND ec.PRPeriodEnd IS NULL
                )
                BEGIN
                    UPDATE PR_EmployeeConcept
                    SET ConceptValue = @rembasica,
                        ConceptValueLo = @rembasica,
                        ConceptValueEx = 0,
                        CostCenter = CASE
                            WHEN NULLIF(LTRIM(RTRIM(ISNULL(CostCenter, ''))), '') IS NULL
                                THEN @cc_rem
                            ELSE CostCenter
                        END,
                        CostCenterCode = CASE
                            WHEN NULLIF(LTRIM(RTRIM(ISNULL(CostCenterCode, ''))), '') IS NULL
                                THEN @ccname_rem
                            ELSE CostCenterCode
                        END,
                        XLastUser = NULLIF(LTRIM(RTRIM(@xlastuser)), ''),
                        XLastDate = GETDATE()
                    WHERE Company = @cia
                      AND Person = @person
                      AND Concept = @concept_rembasica
                      AND PayRollType = @payroll_rem
                      AND FlagFrecuencyType = 'P'
                      AND PRPeriodEnd IS NULL
                      AND (
                            ISNULL(ConceptValue, 0) <> @rembasica
                         OR ISNULL(ConceptValueLo, 0) <> @rembasica
                      );
                END
                ELSE
                BEGIN
                    IF @entry_rem IS NOT NULL
                    BEGIN
                        SELECT TOP 1 @period_rem = p.PRPeriod
                        FROM PR_Period p (NOLOCK)
                        WHERE p.Company = @cia
                          AND p.PayRollType = @payroll_rem
                          AND @entry_rem BETWEEN p.DateBegin AND p.DateEnd
                        ORDER BY p.PRPeriod;

                        IF @period_rem IS NULL
                            SELECT TOP 1 @period_rem = p.PRPeriod
                            FROM PR_Period p (NOLOCK)
                            WHERE p.Company = @cia
                              AND p.PayRollType = @payroll_rem
                              AND p.DateBegin >= @entry_rem
                            ORDER BY p.DateBegin ASC, p.PRPeriod ASC;

                        IF @period_rem IS NULL
                            SELECT TOP 1 @period_rem = p.PRPeriod
                            FROM PR_Period p (NOLOCK)
                            WHERE p.Company = @cia
                              AND p.PayRollType = @payroll_rem
                            ORDER BY p.PRPeriod DESC;
                    END;

                    /* Al inactivar no crear permanentes nuevos (se cierran luego y
                       pueden chocar PK con temporales ya cerrados del mismo periodo). */
                    IF @period_rem IS NOT NULL AND @status <> 'Y'
                    BEGIN
                        IF EXISTS (
                            SELECT 1
                            FROM PR_EmployeeConcept ec (NOLOCK)
                            WHERE ec.Company = @cia
                              AND ec.Person = @person
                              AND ec.Concept = @concept_rembasica
                              AND ec.PayRollType = @payroll_rem
                              AND ec.PRPeriodStart = @period_rem
                              AND ISNULL(LTRIM(RTRIM(ec.CostCenter)), '') = ISNULL(LTRIM(RTRIM(@cc_rem)), '')
                        )
                        BEGIN
                            UPDATE PR_EmployeeConcept
                            SET FlagFrecuencyType = 'P',
                                PRPeriodEnd = NULL,
                                ConceptValue = @rembasica,
                                ConceptValueLo = @rembasica,
                                ConceptValueEx = 0,
                                CostCenter = @cc_rem,
                                CostCenterCode = @ccname_rem,
                                XLastUser = NULLIF(LTRIM(RTRIM(@xlastuser)), ''),
                                XLastDate = GETDATE()
                            WHERE Company = @cia
                              AND Person = @person
                              AND Concept = @concept_rembasica
                              AND PayRollType = @payroll_rem
                              AND PRPeriodStart = @period_rem
                              AND ISNULL(LTRIM(RTRIM(CostCenter)), '') = ISNULL(LTRIM(RTRIM(@cc_rem)), '');
                        END
                        ELSE
                            INSERT INTO PR_EmployeeConcept (
                                Person, Company, Concept, PayRollType, PRPeriodStart, CostCenter,
                                PRPeriodEnd, ConceptValue, Application, ConceptCurrency, Comments,
                                FlagApplyFormula, FlagFrecuencyType, ReplicationUnit,
                                XLastUser, XLastDate, ConceptValueLo, ConceptValueEx, ExchangeRate,
                                CostCenterCode, Project, ProjectCode, PercentageDistribution, FlagCopy
                            )
                            VALUES (
                                @person, @cia, @concept_rembasica, @payroll_rem, @period_rem, @cc_rem,
                                NULL, @rembasica, NULL, 'LO', NULL,
                                'N', 'P', @rep_rem,
                                NULLIF(LTRIM(RTRIM(@xlastuser)), ''), GETDATE(), @rembasica, 0, 0,
                                @ccname_rem, '', '', 'A', NULL
                            );
                    END
                END
            END
        END
    END;

    /* Sincroniza FLAG_ASIG_FAM permanente con el check de ficha */
    BEGIN
        DECLARE @concept_flag_asig VARCHAR(20) = NULL;
        DECLARE @payroll_sync VARCHAR(20) = NULL;
        DECLARE @cc_sync VARCHAR(20) = '';
        DECLARE @ccname_sync VARCHAR(20) = '';
        DECLARE @rep_sync VARCHAR(20) = 'LIMA';
        DECLARE @period_sync VARCHAR(10) = NULL;
        DECLARE @entry_sync DATETIME = NULL;

        SELECT TOP 1 @concept_flag_asig = c.Concept
        FROM PR_Concept c (NOLOCK)
        WHERE c.Company = @cia
          AND c.Status = 'A'
          AND LTRIM(RTRIM(ISNULL(c.FormulaCode, ''))) = 'FLAG_ASIG_FAM'
        ORDER BY c.Concept;

        IF @concept_flag_asig IS NOT NULL
        BEGIN
            IF @flagasigfamiliar <> 'Y'
            BEGIN
                DELETE ec
                FROM PR_EmployeeConcept ec
                INNER JOIN PR_Concept c
                    ON c.Concept = ec.Concept AND c.Company = ec.Company
                WHERE ec.Company = @cia
                  AND ec.Person = @person
                  AND ec.FlagFrecuencyType = 'P'
                  AND ec.PRPeriodEnd IS NULL
                  AND LTRIM(RTRIM(ISNULL(c.FormulaCode, ''))) = 'FLAG_ASIG_FAM';
            END
            ELSE
            BEGIN
                SELECT
                    @payroll_sync = e.PayRollType,
                    @cc_sync = ISNULL(e.CostCenter, ''),
                    @ccname_sync = ISNULL(e.Costcentername, ISNULL(e.CostCenter, '')),
                    @entry_sync = ISNULL(e.ReEntryDate, e.EntryDate)
                FROM PR_Employee e (NOLOCK)
                WHERE e.Company = @cia AND e.Person = @person;

                SELECT TOP 1 @rep_sync = ISNULL(NULLIF(LTRIM(RTRIM(p.ReplicationUnit)), ''), 'LIMA')
                FROM SY_Person p (NOLOCK)
                WHERE p.Person = @person;

                IF @payroll_sync IS NOT NULL
                   AND EXISTS (
                        SELECT 1
                        FROM PR_EmployeeConcept ec (NOLOCK)
                        WHERE ec.Company = @cia
                          AND ec.Person = @person
                          AND ec.Concept = @concept_flag_asig
                          AND ec.PayRollType = @payroll_sync
                          AND ec.FlagFrecuencyType = 'P'
                          AND ec.PRPeriodEnd IS NULL
                   )
                BEGIN
                    UPDATE PR_EmployeeConcept
                    SET ConceptValue = 1,
                        ConceptValueLo = 1,
                        ConceptValueEx = 0,
                        XLastUser = NULLIF(LTRIM(RTRIM(@xlastuser)), ''),
                        XLastDate = GETDATE()
                    WHERE Company = @cia
                      AND Person = @person
                      AND Concept = @concept_flag_asig
                      AND PayRollType = @payroll_sync
                      AND FlagFrecuencyType = 'P'
                      AND PRPeriodEnd IS NULL
                      AND ISNULL(ConceptValue, 0) <> 1;
                END
                /* Al inactivar no recrear permanente: suele existir ya como temporal
                   con la misma PK (periodo ingreso + CC) tras un cierre previo. */
                ELSE IF @payroll_sync IS NOT NULL AND @status <> 'Y'
                BEGIN
                    IF @entry_sync IS NOT NULL
                    BEGIN
                        SELECT TOP 1 @period_sync = p.PRPeriod
                        FROM PR_Period p (NOLOCK)
                        WHERE p.Company = @cia
                          AND p.PayRollType = @payroll_sync
                          AND @entry_sync BETWEEN p.DateBegin AND p.DateEnd
                        ORDER BY p.PRPeriod;

                        IF @period_sync IS NULL
                            SELECT TOP 1 @period_sync = p.PRPeriod
                            FROM PR_Period p (NOLOCK)
                            WHERE p.Company = @cia
                              AND p.PayRollType = @payroll_sync
                              AND p.DateBegin >= @entry_sync
                            ORDER BY p.DateBegin ASC, p.PRPeriod ASC;

                        IF @period_sync IS NULL
                            SELECT TOP 1 @period_sync = p.PRPeriod
                            FROM PR_Period p (NOLOCK)
                            WHERE p.Company = @cia
                              AND p.PayRollType = @payroll_sync
                            ORDER BY p.PRPeriod DESC;
                    END;

                    IF @period_sync IS NOT NULL
                    BEGIN
                        IF EXISTS (
                            SELECT 1
                            FROM PR_EmployeeConcept ec (NOLOCK)
                            WHERE ec.Company = @cia
                              AND ec.Person = @person
                              AND ec.Concept = @concept_flag_asig
                              AND ec.PayRollType = @payroll_sync
                              AND ec.PRPeriodStart = @period_sync
                              AND ISNULL(LTRIM(RTRIM(ec.CostCenter)), '') = ISNULL(LTRIM(RTRIM(@cc_sync)), '')
                        )
                        BEGIN
                            UPDATE PR_EmployeeConcept
                            SET FlagFrecuencyType = 'P',
                                PRPeriodEnd = NULL,
                                ConceptValue = 1,
                                ConceptValueLo = 1,
                                ConceptValueEx = 0,
                                CostCenter = @cc_sync,
                                CostCenterCode = @ccname_sync,
                                XLastUser = NULLIF(LTRIM(RTRIM(@xlastuser)), ''),
                                XLastDate = GETDATE()
                            WHERE Company = @cia
                              AND Person = @person
                              AND Concept = @concept_flag_asig
                              AND PayRollType = @payroll_sync
                              AND PRPeriodStart = @period_sync
                              AND ISNULL(LTRIM(RTRIM(CostCenter)), '') = ISNULL(LTRIM(RTRIM(@cc_sync)), '');
                        END
                        ELSE
                            INSERT INTO PR_EmployeeConcept (
                                Person, Company, Concept, PayRollType, PRPeriodStart, CostCenter,
                                PRPeriodEnd, ConceptValue, Application, ConceptCurrency, Comments,
                                FlagApplyFormula, FlagFrecuencyType, ReplicationUnit,
                                XLastUser, XLastDate, ConceptValueLo, ConceptValueEx, ExchangeRate,
                                CostCenterCode, Project, ProjectCode, PercentageDistribution, FlagCopy
                            )
                            VALUES (
                                @person, @cia, @concept_flag_asig, @payroll_sync, @period_sync, @cc_sync,
                                NULL, 1, NULL, 'LO', NULL,
                                'N', 'P', @rep_sync,
                                NULLIF(LTRIM(RTRIM(@xlastuser)), ''), GETDATE(), 1, 0, 0,
                                @ccname_sync, '', '', 'A', NULL
                            );
                    END
                END
            END
        END
    END;

    /*
        Sincroniza cupo anual (PR_Employee.DiasVacaciones) → PR_Vacation.Days
        vía sp_pr_actualizar_vacaciones (todos los periodos del trabajador).
        Antes solo tocaba status='A' sin consumo; por eso un cambio a 15 no
        actualizaba periodos con goce ya registrado.
    */
    IF @dias_vac IS NOT NULL
       AND @modo_reingreso <> 'Y'
       AND OBJECT_ID(N'dbo.sp_pr_actualizar_vacaciones', N'P') IS NOT NULL
    BEGIN
        EXEC dbo.sp_pr_actualizar_vacaciones @cia = @cia, @person = @person;
    END
    ELSE IF @dias_vac IS NOT NULL
       AND OBJECT_ID(N'dbo.PR_Vacation', N'U') IS NOT NULL
       AND OBJECT_ID(N'dbo.sp_pr_actualizar_vacaciones', N'P') IS NULL
    BEGIN
        /* Fallback si aún no existe el SP de realineación. */
        UPDATE v
        SET
            v.Days = @dias_vac,
            v.AcquiredDays = CASE
                WHEN ISNULL(v.ConsumedDays, 0) = 0 THEN @dias_vac
                ELSE v.AcquiredDays
            END,
            v.XLastUser = NULLIF(LTRIM(RTRIM(@xlastuser)), ''),
            v.XLastDate = GETDATE()
        FROM PR_Vacation v
        WHERE v.Company = @cia
          AND v.Person = @person
          AND ISNULL(v.Days, 0) <> @dias_vac;
    END

    /* Al inactivar: permanentes → temporales con fin = periodo del cese */
    IF @modo_reingreso = 'N'
       AND @status = 'Y'
       AND @fecha_cese IS NOT NULL
    BEGIN
        EXEC dbo.sp_pr_cerrar_asignaciones_permanentes_cese_web
            @cia = @cia,
            @person = @person,
            @xlastuser = @xlastuser,
            @emit_result = 'N';
    END

    /*
        Histórico auxiliar (PR_HistoricoFechas): solo en reingreso confirmado.
        No interviene en cálculo; solo visualización de ciclos ingreso/cese.
    */
    IF @modo_reingreso = 'Y'
       AND OBJECT_ID(N'dbo.PR_HistoricoFechas', N'U') IS NOT NULL
       AND @fecha_reingreso IS NOT NULL
    BEGIN
        /* Cierra ciclo abierto con el cese previo al reingreso */
        IF @cese_actual IS NOT NULL
        BEGIN
            UPDATE dbo.PR_HistoricoFechas
            SET
                FechaFin = CONVERT(DATETIME, CONVERT(DATE, @cese_actual)),
                XLastUser = NULLIF(LTRIM(RTRIM(@xlastuser)), ''),
                XLastDate = GETDATE()
            WHERE Company = @cia
              AND Person = @person
              AND FechaFin IS NULL
              AND CONVERT(DATE, FechaInicio) < CONVERT(DATE, @fecha_reingreso);
        END

        IF NOT EXISTS (
            SELECT 1
            FROM dbo.PR_HistoricoFechas
            WHERE Company = @cia
              AND Person = @person
              AND CONVERT(DATE, FechaInicio) = CONVERT(DATE, @fecha_reingreso)
        )
        BEGIN
            INSERT INTO dbo.PR_HistoricoFechas (
                Company, Person, FechaInicio, FechaFin, XLastUser, XLastDate
            )
            VALUES (
                @cia,
                @person,
                CONVERT(DATETIME, CONVERT(DATE, @fecha_reingreso)),
                NULL,
                NULLIF(LTRIM(RTRIM(@xlastuser)), ''),
                GETDATE()
            );
        END
        ELSE
        BEGIN
            UPDATE dbo.PR_HistoricoFechas
            SET
                FechaFin = NULL,
                XLastUser = NULLIF(LTRIM(RTRIM(@xlastuser)), ''),
                XLastDate = GETDATE()
            WHERE Company = @cia
              AND Person = @person
              AND CONVERT(DATE, FechaInicio) = CONVERT(DATE, @fecha_reingreso);
        END
    END

    /*
        Reingreso: realinea periodos vacacionales al MD de ReEntryDate
        (borra ControlYear < año reingreso) y crea faltantes.
    */
    IF @modo_reingreso = 'Y'
       AND @fecha_reingreso IS NOT NULL
       AND OBJECT_ID(N'dbo.sp_pr_actualizar_vacaciones', N'P') IS NOT NULL
    BEGIN
        EXEC dbo.sp_pr_actualizar_vacaciones @cia = @cia, @person = @person;

        IF OBJECT_ID(N'dbo.sp_pr_generar_periodos_vacacionales_web', N'P') IS NOT NULL
        BEGIN
            DECLARE @gen_vac TABLE (
                personas_procesadas INT,
                periodos_creados INT,
                periodos_actualizados INT,
                mensaje VARCHAR(200)
            );

            INSERT INTO @gen_vac
            EXEC dbo.sp_pr_generar_periodos_vacacionales_web
                @company = @cia,
                @payrolltype = '0',
                @personlist = @person,
                @solo_activos = 'N',
                @xlastuser = @xlastuser;
        END
    END
END
GO
