/*
    Genera TXT Telecrédito BCP de TODAS las unidades seleccionadas
    (Pago por Unidad / hm_alamo) en una sola ejecución.

    Requiere #TelecreditoPersonas (person) con los trabajadores marcados.
    Devuelve: replicationunit, orden, linea_txt.
    Cuenta origen = SY_ReplicationUnit.bcpAccount de cada unidad.
*/
CREATE OR ALTER PROCEDURE [dbo].[sp_pr_generar_pago_unidad_masivo_web]
    @payroll_desc        VARCHAR(100),
    @proceso_desc        VARCHAR(100),
    @par_period          VARCHAR(8),
    @par_concept         VARCHAR(40),
    @par_currency        VARCHAR(2) = 'LO',
    @par_paydate         DATETIME = NULL,
    @todos_bancos        CHAR(1) = 'N',
    @par_referencia      VARCHAR(40) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SET @payroll_desc = LTRIM(RTRIM(ISNULL(@payroll_desc, '')));
    SET @proceso_desc = LTRIM(RTRIM(ISNULL(@proceso_desc, '')));
    SET @par_period = LTRIM(RTRIM(ISNULL(@par_period, '')));
    SET @par_concept = LTRIM(RTRIM(ISNULL(@par_concept, '')));
    IF RTRIM(ISNULL(@par_currency, '')) = '' SET @par_currency = 'LO';
    IF @par_paydate IS NULL SET @par_paydate = GETDATE();
    IF RTRIM(ISNULL(@todos_bancos, '')) = '' SET @todos_bancos = 'N';
    SET @todos_bancos = UPPER(@todos_bancos);
    IF @todos_bancos NOT IN ('Y', 'N') SET @todos_bancos = 'N';
    SET @par_referencia = LTRIM(RTRIM(ISNULL(@par_referencia, '')));

    IF OBJECT_ID('tempdb..#TelecreditoPersonas') IS NULL
    BEGIN
        RAISERROR('Falta la tabla temporal #TelecreditoPersonas con los trabajadores seleccionados.', 16, 1);
        RETURN;
    END;

    DECLARE @moneda_txt      VARCHAR(4);
    DECLARE @tipo_proceso    VARCHAR(1);
    DECLARE @tipo_cta_origen VARCHAR(1);
    DECLARE @ref_base        VARCHAR(40);
    DECLARE @fecha_txt       VARCHAR(8);
    DECLARE @unidad          VARCHAR(20);
    DECLARE @cuenta_origen   VARCHAR(20);
    DECLARE @unidad_label    VARCHAR(40);
    DECLARE @ref_planilla    VARCHAR(40);
    DECLARE @total_reg       INT;
    DECLARE @monto_total     DECIMAL(18, 2);
    DECLARE @checksum        BIGINT;
    DECLARE @linea_cabecera  VARCHAR(500);
    DECLARE @cta_chk         VARCHAR(20);
    DECLARE @parte_chk       VARCHAR(30);
    DECLARE @cant_txt        VARCHAR(6);
    DECLARE @monto_ent       VARCHAR(14);
    DECLARE @monto_dec       VARCHAR(2);
    DECLARE @chk_txt         VARCHAR(15);
    DECLARE @unidad_sin_cta  VARCHAR(20);

    SET @moneda_txt = CASE WHEN @par_currency = 'EX' THEN '1001' ELSE '0001' END;
    SET @tipo_cta_origen = 'C';
    SET @fecha_txt = CONVERT(VARCHAR(8), @par_paydate, 112);

    SET @tipo_proceso = NULL;
    SELECT TOP 1
        @tipo_proceso = LEFT(LTRIM(RTRIM(ISNULL(CAST(pt.subtype AS VARCHAR(10)), ''))), 1)
    FROM PR_ProcessType pt (NOLOCK)
    WHERE LTRIM(RTRIM(ISNULL(pt.Description, ''))) = @proceso_desc
    ORDER BY pt.Company;

    SET @tipo_proceso = NULLIF(LTRIM(RTRIM(ISNULL(@tipo_proceso, ''))), '');
    IF @tipo_proceso IS NULL SET @tipo_proceso = '1';
    IF @tipo_proceso NOT IN ('G', 'V', 'M', 'P', 'T', '4', '0', 'X', 'Z', '1')
        SET @tipo_proceso = '1';

    IF @par_referencia <> ''
        SET @ref_base = LEFT(@par_referencia, 40);
    ELSE
        SET @ref_base = LEFT('PLANILLA HABERES ' + ISNULL(@proceso_desc, ''), 40);

    IF @ref_base IS NULL OR LTRIM(RTRIM(@ref_base)) = ''
        SET @ref_base = 'PLANILLA HABERES';

    ;WITH PersonasSel AS (
        SELECT DISTINCT LTRIM(RTRIM(tp.person)) AS person
        FROM #TelecreditoPersonas tp
        WHERE LTRIM(RTRIM(ISNULL(tp.person, ''))) <> ''
    ),
    Pagos AS (
        SELECT
            epc.company,
            epc.person,
            SUM(
                CASE
                    WHEN @par_currency = 'EX' THEN ISNULL(epc.conceptvalueex, 0)
                    ELSE ISNULL(epc.conceptvaluelo, 0)
                END
            ) AS importe
        FROM pr_employeepayrollconcept epc (NOLOCK)
            INNER JOIN PersonasSel ps ON ps.person = epc.person
            INNER JOIN PR_PayRollType pt (NOLOCK)
                ON pt.Company = epc.Company
               AND pt.PayRollType = epc.PayRollType
               AND LTRIM(RTRIM(ISNULL(pt.Description, ''))) = @payroll_desc
            INNER JOIN PR_ProcessType prt (NOLOCK)
                ON prt.Company = epc.Company
               AND prt.ProcessType = epc.ProcessType
               AND LTRIM(RTRIM(ISNULL(prt.Description, ''))) = @proceso_desc
            INNER JOIN PR_Concept pc (NOLOCK)
                ON pc.Company = epc.Company
               AND pc.Concept = epc.Concept
               AND (
                    LTRIM(RTRIM(ISNULL(pc.Concept, ''))) = @par_concept
                 OR LTRIM(RTRIM(ISNULL(pc.Description, ''))) = @par_concept
                 OR LTRIM(RTRIM(ISNULL(pc.FormulaCode, ''))) = @par_concept
               )
        WHERE epc.prperiod = @par_period
        GROUP BY epc.company, epc.person
        HAVING SUM(
            CASE
                WHEN @par_currency = 'EX' THEN ISNULL(epc.conceptvalueex, 0)
                ELSE ISNULL(epc.conceptvaluelo, 0)
            END
        ) > 0
    ),
    DetalleBase AS (
        SELECT
            LTRIM(RTRIM(ISNULL(sp.ReplicationUnit, ''))) AS unidad,
            e.person,
            CASE
                WHEN ISNULL(tat.abrev, '') = 'B'
                     OR UPPER(ISNULL(tat.description, '')) LIKE '%INTERBANCARIA%'
                THEN CASE
                    WHEN LEN(cci.cci_digits) = 20
                     AND cci.cci_digits NOT LIKE '%[^0-9]%'
                    THEN cci.cci_digits
                    ELSE ''
                END
                WHEN e.salarybank = m.creditobank
                THEN LEFT(LTRIM(RTRIM(ISNULL(e.salaryaccount, ''))), 20)
                ELSE LEFT(LTRIM(RTRIM(ISNULL(e.socialassistancenumber, ''))), 20)
            END AS cuenta,
            CASE
                WHEN ISNULL(tat.abrev, '') = 'B'
                     OR UPPER(ISNULL(tat.description, '')) LIKE '%INTERBANCARIA%'
                    THEN 'B'
                WHEN e.salarybank = m.creditobank
                    THEN LEFT(ISNULL(tat.abrev, 'A'), 1)
                ELSE 'B'
            END AS tipocuenta,
            CASE
                WHEN ISNULL(pdt.PDT, '') = '01' THEN '1'
                WHEN ISNULL(pdt.PDT, '') IN ('03', '04') THEN '3'
                WHEN ISNULL(pdt.PDT, '') = '07' THEN '4'
                WHEN ISNULL(pdt.PDT, '') = '1' THEN '1'
                WHEN ISNULL(pdt.PDT, '') IN ('3', '4') THEN '3'
                ELSE '1'
            END AS tipodocumento,
            LEFT(LTRIM(RTRIM(
                COALESCE(
                    NULLIF(LTRIM(RTRIM(ISNULL(sp.DocumentNumberBcp, ''))), ''),
                    NULLIF(LTRIM(RTRIM(ISNULL(sp.DocumentNumber, ''))), ''),
                    LTRIM(RTRIM(ISNULL(sp.Ruc, '')))
                )
            )), 12) AS numerodocumento,
            LEFT(LTRIM(RTRIM(
                ISNULL(sp.lastname1, '') + ' ' +
                ISNULL(sp.lastname2, '') + ' ' +
                ISNULL(sp.name1, '') + ' ' +
                ISNULL(sp.name2, '')
            )), 75) AS nombre,
            LEFT(LTRIM(RTRIM(
                'Referencia Beneficiario ' + LTRIM(RTRIM(
                    COALESCE(
                        NULLIF(LTRIM(RTRIM(ISNULL(sp.DocumentNumberBcp, ''))), ''),
                        NULLIF(LTRIM(RTRIM(ISNULL(sp.DocumentNumber, ''))), ''),
                        LTRIM(RTRIM(ISNULL(sp.Ruc, '')))
                    )
                ))
            )), 40) AS refbeneficiario,
            LEFT(LTRIM(RTRIM(
                'Ref Emp ' + LTRIM(RTRIM(
                    COALESCE(
                        NULLIF(LTRIM(RTRIM(ISNULL(sp.DocumentNumberBcp, ''))), ''),
                        NULLIF(LTRIM(RTRIM(ISNULL(sp.DocumentNumber, ''))), ''),
                        LTRIM(RTRIM(ISNULL(sp.Ruc, '')))
                    )
                ))
            )), 20) AS refempresa,
            p.importe
        FROM PR_Employee e (NOLOCK)
            INNER JOIN SY_Person sp (NOLOCK) ON sp.person = e.person
            INNER JOIN pr_mapping m (NOLOCK) ON m.company = e.company
            INNER JOIN Pagos p ON p.person = e.person AND p.company = e.company
            INNER JOIN PersonasSel ps ON ps.person = e.person
            INNER JOIN PR_PayRollType pt2 (NOLOCK)
                ON pt2.Company = e.Company
               AND pt2.PayRollType = e.PayRollType
               AND LTRIM(RTRIM(ISNULL(pt2.Description, ''))) = @payroll_desc
            LEFT JOIN TE_accounttype tat ON tat.AccountType = e.SalaryAccountType
            LEFT JOIN SY_PersonDocumentType pdt
                ON pdt.PersonDocumentType = sp.EmployeeDocumentType
            OUTER APPLY (
                SELECT
                    REPLACE(REPLACE(REPLACE(REPLACE(
                        COALESCE(
                            NULLIF(LTRIM(RTRIM(ISNULL(e.socialassistancenumber, ''))), ''),
                            CASE
                                WHEN LEN(LTRIM(RTRIM(ISNULL(e.salaryaccount, '')))) >= 18
                                THEN LTRIM(RTRIM(e.salaryaccount))
                                ELSE ''
                            END
                        ),
                        ' ', ''
                    ), '-', ''), '.', ''), '/', '') AS cci_digits
            ) cci
        WHERE LTRIM(RTRIM(ISNULL(sp.ReplicationUnit, ''))) <> ''
          AND ISNULL(m.creditobank, '') <> ''
          AND (
                (
                    @todos_bancos = 'N'
                    AND e.salarybank = m.creditobank
                    AND ISNULL(e.salaryaccount, '') <> ''
                )
             OR (
                    @todos_bancos = 'Y'
                    AND (
                        (
                            e.salarybank = m.creditobank
                            AND ISNULL(e.salaryaccount, '') <> ''
                            AND NOT (
                                ISNULL(tat.abrev, '') = 'B'
                             OR UPPER(ISNULL(tat.description, '')) LIKE '%INTERBANCARIA%'
                            )
                        )
                     OR (
                            (
                                ISNULL(tat.abrev, '') = 'B'
                             OR UPPER(ISNULL(tat.description, '')) LIKE '%INTERBANCARIA%'
                            )
                            AND (
                                ISNULL(e.socialassistancenumber, '') <> ''
                             OR LEN(LTRIM(RTRIM(ISNULL(e.salaryaccount, '')))) >= 18
                            )
                        )
                    )
                )
          )
          AND sp.status = 'A'
          AND (
                CASE
                    WHEN e.status IS NULL THEN 'N'
                    WHEN e.status = '' THEN 'N'
                    WHEN e.status = 'N' THEN 'N'
                    ELSE 'Y'
                END = 'N'
             OR e.ineffectivedate >= GETDATE()
          )
    )
    SELECT
        unidad,
        person,
        cuenta,
        tipocuenta,
        tipodocumento,
        numerodocumento,
        nombre,
        refbeneficiario,
        refempresa,
        importe,
        RIGHT(REPLICATE('0', 14) + CAST(CAST(ROUND(ISNULL(importe, 0), 2, 0) AS BIGINT) AS VARCHAR(20)), 14) +
        '.' +
        RIGHT(
            '00' + CAST(
                ABS(
                    CAST(ROUND(ISNULL(importe, 0) * 100, 0) AS BIGINT) -
                    CAST(ROUND(ISNULL(importe, 0), 2, 0) AS BIGINT) * 100
                ) AS VARCHAR(3)
            ),
            2
        ) AS importe_fmt
    INTO #DetalleAll
    FROM DetalleBase
    WHERE LTRIM(RTRIM(ISNULL(cuenta, ''))) <> '';

    SELECT TOP 1 @unidad_sin_cta = d.unidad
    FROM #DetalleAll d
        LEFT JOIN SY_ReplicationUnit ru (NOLOCK)
            ON LTRIM(RTRIM(ru.ReplicationUnit)) = d.unidad
    WHERE NULLIF(LTRIM(RTRIM(ISNULL(ru.bcpAccount, ''))), '') IS NULL
    ORDER BY d.unidad;

    IF @unidad_sin_cta IS NOT NULL
    BEGIN
        RAISERROR('La unidad %s no tiene Nro Cuenta BCP configurada.', 16, 1, @unidad_sin_cta);
        RETURN;
    END;

    CREATE TABLE #Salida (
        replicationunit VARCHAR(20) NOT NULL,
        orden           INT NOT NULL,
        linea_txt       VARCHAR(500) NOT NULL
    );

    DECLARE cur_unidad CURSOR LOCAL FAST_FORWARD FOR
        SELECT DISTINCT unidad
        FROM #DetalleAll
        ORDER BY unidad;

    OPEN cur_unidad;
    FETCH NEXT FROM cur_unidad INTO @unidad;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        SELECT
            @cuenta_origen = LEFT(LTRIM(RTRIM(ISNULL(ru.bcpAccount, ''))), 20),
            @unidad_label = LEFT(
                NULLIF(LTRIM(RTRIM(ISNULL(ru.Description, ''))), ''),
                20
            )
        FROM SY_ReplicationUnit ru (NOLOCK)
        WHERE ru.ReplicationUnit = @unidad;

        IF NULLIF(LTRIM(RTRIM(ISNULL(@unidad_label, ''))), '') IS NULL
            SET @unidad_label = LEFT(LTRIM(RTRIM(ISNULL(@unidad, ''))), 20);

        IF NULLIF(LTRIM(RTRIM(ISNULL(@unidad_label, ''))), '') IS NOT NULL
            AND LEFT(UPPER(LTRIM(@ref_base)) + ' ', LEN(LTRIM(@unidad_label)) + 1)
                <> UPPER(LTRIM(@unidad_label)) + ' '
            SET @ref_planilla = LEFT(LTRIM(@unidad_label) + ' ' + LTRIM(@ref_base), 40);
        ELSE
            SET @ref_planilla = LEFT(@ref_base, 40);

        SELECT
            @total_reg = COUNT(*),
            @monto_total = ISNULL(SUM(importe), 0)
        FROM #DetalleAll
        WHERE unidad = @unidad;

        IF @total_reg > 0
        BEGIN
            SET @checksum = 0;
            SET @cta_chk = LTRIM(RTRIM(ISNULL(@cuenta_origen, '')));

            IF LEN(@cta_chk) > 3
            BEGIN
                SET @parte_chk = LTRIM(RTRIM(SUBSTRING(@cta_chk, 4, LEN(@cta_chk) - 3)));
                IF @parte_chk <> '' AND ISNUMERIC(@parte_chk) = 1
                    SET @checksum = @checksum + CAST(@parte_chk AS BIGINT);
            END;

            SELECT @checksum = @checksum + ISNULL(SUM(
                CASE
                    WHEN LTRIM(RTRIM(ISNULL(cuenta, ''))) = '' THEN CAST(0 AS BIGINT)
                    WHEN tipocuenta IN ('A', 'M', 'C') THEN
                        CASE
                            WHEN LEN(LTRIM(RTRIM(cuenta))) > 3 THEN
                                CASE
                                    WHEN ISNUMERIC(LTRIM(RTRIM(SUBSTRING(LTRIM(RTRIM(cuenta)), 4, LEN(LTRIM(RTRIM(cuenta))) - 3)))) = 1
                                    THEN CAST(LTRIM(RTRIM(SUBSTRING(LTRIM(RTRIM(cuenta)), 4, LEN(LTRIM(RTRIM(cuenta))) - 3))) AS BIGINT)
                                    ELSE CAST(0 AS BIGINT)
                                END
                            ELSE CAST(0 AS BIGINT)
                        END
                    ELSE
                        CASE
                            WHEN ISNUMERIC(LTRIM(RTRIM(RIGHT(LTRIM(RTRIM(cuenta)), 10)))) = 1
                            THEN CAST(LTRIM(RTRIM(RIGHT(LTRIM(RTRIM(cuenta)), 10))) AS BIGINT)
                            ELSE CAST(0 AS BIGINT)
                        END
                END
            ), 0)
            FROM #DetalleAll
            WHERE unidad = @unidad;

            SET @cant_txt = RIGHT(REPLICATE('0', 6) + CAST(@total_reg AS VARCHAR(10)), 6);
            SET @monto_ent = RIGHT(
                REPLICATE('0', 14) + CAST(CAST(ROUND(ISNULL(@monto_total, 0), 2, 0) AS BIGINT) AS VARCHAR(20)),
                14
            );
            SET @monto_dec = RIGHT(
                '00' + CAST(
                    ABS(
                        CAST(ROUND(ISNULL(@monto_total, 0) * 100, 0) AS BIGINT) -
                        CAST(ROUND(ISNULL(@monto_total, 0), 2, 0) AS BIGINT) * 100
                    ) AS VARCHAR(3)
                ),
                2
            );
            SET @chk_txt = RIGHT(REPLICATE('0', 15) + CAST(ISNULL(@checksum, 0) AS VARCHAR(20)), 15);
            SET @cuenta_origen = LEFT(ISNULL(@cuenta_origen, '') + REPLICATE(' ', 20), 20);
            SET @ref_planilla = LEFT(ISNULL(@ref_planilla, '') + REPLICATE(' ', 40), 40);

            IF LEN(@cant_txt) <> 6 OR LEN(@fecha_txt) <> 8
            BEGIN
                RAISERROR('Cabecera Telecrédito inválida: cantidad/fecha con longitud incorrecta.', 16, 1);
                RETURN;
            END;

            SET @linea_cabecera =
                '1' +
                @cant_txt +
                @fecha_txt +
                LEFT(ISNULL(@tipo_proceso, '1'), 1) +
                LEFT(ISNULL(@tipo_cta_origen, 'C'), 1) +
                LEFT(ISNULL(@moneda_txt, '0001') + '0001', 4) +
                @cuenta_origen +
                @monto_ent +
                '.' +
                @monto_dec +
                @ref_planilla +
                @chk_txt;

            IF LEN(@linea_cabecera) <> 113
               OR SUBSTRING(@linea_cabecera, 8, 2) NOT LIKE '2[0-9]'
               OR SUBSTRING(@linea_cabecera, 16, 1) NOT IN ('G', 'V', 'M', 'P', 'T', '4', '0', 'X', 'Z')
               OR SUBSTRING(@linea_cabecera, 17, 1) NOT IN ('C', 'M')
            BEGIN
                RAISERROR(
                    'Cabecera Telecrédito BCP inválida (len/fecha/subtipo/tipo cta). No se genera el TXT.',
                    16,
                    1
                );
                RETURN;
            END;

            INSERT INTO #Salida (replicationunit, orden, linea_txt)
            VALUES (@unidad, 0, @linea_cabecera);

            INSERT INTO #Salida (replicationunit, orden, linea_txt)
            SELECT
                @unidad,
                ROW_NUMBER() OVER (ORDER BY nombre, person),
                '2' +
                tipocuenta +
                LEFT(cuenta + REPLICATE(' ', 20), 20) +
                tipodocumento +
                LEFT(numerodocumento + REPLICATE(' ', 12), 12) +
                '   ' +
                LEFT(nombre + REPLICATE(' ', 75), 75) +
                LEFT(refbeneficiario + REPLICATE(' ', 40), 40) +
                LEFT(refempresa + REPLICATE(' ', 20), 20) +
                LEFT(ISNULL(@moneda_txt, '0001') + '0001', 4) +
                importe_fmt +
                'S'
            FROM #DetalleAll
            WHERE unidad = @unidad;
        END;

        FETCH NEXT FROM cur_unidad INTO @unidad;
    END;

    CLOSE cur_unidad;
    DEALLOCATE cur_unidad;

    SELECT replicationunit, orden, linea_txt
    FROM #Salida
    ORDER BY replicationunit, orden;
END
GO
