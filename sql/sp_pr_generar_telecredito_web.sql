/*
    Genera líneas del archivo Telecrédito BCP (cabecera tipo 1 + detalle tipo 2).
    Si SY_Company.FlagBcpCorporativo = Y (columna solo en hm_globaltec), usa el
    formato corporativo: cabecera #1H (107) y detalle con espacio + 2 (137).
    Requiere tabla temporal #TelecreditoPersonas (person) creada por la app web
    con los trabajadores seleccionados antes de ejecutar este SP.
    @todos_bancos: N = solo cuenta propia BCP/creditobank; Y = propia + interbancarios (CCI).
    @par_referencia: texto cabecera TXT (40 chars). Si vacío, usa PLANILLA HABERES + proceso.
    Cuenta interbancaria (abrev B / INTERBANCARIA) → CCI (SocialAssistanceNumber;
    si está vacío, SalaryAccount de 18+ dígitos) y tipo B,
    aunque el banco del trabajador coincida con creditobank.
    Mismo banco y cuenta propia → SalaryAccount (A/M/C/P); otro banco → CCI (B).
*/
CREATE OR ALTER PROCEDURE [dbo].[sp_pr_generar_telecredito_web]
    @par_company     VARCHAR(10),
    @par_currency    VARCHAR(2),
    @par_concept     VARCHAR(20),
    @par_payrolltype VARCHAR(20),
    @par_period      VARCHAR(8),
    @par_processtype VARCHAR(20),
    @par_paydate     DATETIME = NULL,
    @todos_bancos    CHAR(1) = 'N',
    @par_referencia  VARCHAR(40) = NULL
AS
BEGIN
    SET NOCOUNT ON;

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
    END

    DECLARE @moneda_txt      VARCHAR(4);
    DECLARE @tipo_proceso    VARCHAR(1);
    DECLARE @cuenta_origen   VARCHAR(20);
    DECLARE @tipo_cta_origen VARCHAR(1);
    DECLARE @ref_planilla    VARCHAR(40);
    DECLARE @concepto_desc   VARCHAR(40);
    DECLARE @total_reg       INT;
    DECLARE @monto_total     DECIMAL(18, 2);
    DECLARE @checksum        BIGINT;
    DECLARE @linea_cabecera  VARCHAR(500);
    DECLARE @cta_chk         VARCHAR(20);
    DECLARE @parte_chk       VARCHAR(30);
    DECLARE @bcp_corporativo CHAR(1) = 'N';
    DECLARE @moneda_corp     CHAR(2);
    DECLARE @sql_flag        NVARCHAR(500);

    SET @moneda_txt = CASE WHEN @par_currency = 'EX' THEN '1001' ELSE '0001' END;

    SELECT @concepto_desc = LTRIM(RTRIM(ISNULL(pc.Description, @par_concept)))
    FROM PR_Concept pc
    WHERE pc.Company = @par_company
      AND pc.Concept = @par_concept;

    SELECT @cuenta_origen = LEFT(LTRIM(RTRIM(ISNULL(ba.BankAccountNumber, ''))), 20)
    FROM TE_BankAccount ba
    WHERE ba.Company = @par_company
      AND ba.Bank = (SELECT CreditoBank FROM PR_Mapping WHERE Company = @par_company)
      AND ba.accountcurrency = @par_currency;

    SELECT @tipo_cta_origen = LEFT(ISNULL(tat.abrev, 'C'), 1)
    FROM te_accounttype tat
    WHERE tat.AccountType = (
        SELECT SalaryAccountType FROM PR_Mapping WHERE Company = @par_company
    );

    SELECT
        @tipo_proceso = LEFT(LTRIM(RTRIM(ISNULL(CAST(pt.subtype AS VARCHAR(10)), ''))), 1),
        @ref_planilla = LEFT(
            'PLANILLA HABERES ' + LTRIM(RTRIM(ISNULL(pt.Description, ISNULL(pt.ShortName, '')))),
            40
        )
    FROM PR_ProcessType pt
    WHERE pt.ProcessType = @par_processtype;

    IF @tipo_proceso IS NULL OR @tipo_proceso = '' SET @tipo_proceso = '1';
    IF @par_referencia <> ''
        SET @ref_planilla = LEFT(@par_referencia, 40);
    IF @ref_planilla IS NULL OR LTRIM(RTRIM(@ref_planilla)) = '' SET @ref_planilla = 'PLANILLA HABERES';
    IF @tipo_cta_origen IS NULL OR @tipo_cta_origen = '' SET @tipo_cta_origen = 'C';

    ;WITH PersonasSel AS (
        SELECT DISTINCT LTRIM(RTRIM(tp.person)) AS person
        FROM #TelecreditoPersonas tp
        WHERE LTRIM(RTRIM(ISNULL(tp.person, ''))) <> ''
    ),
    Pagos AS (
        SELECT
            epc.person,
            SUM(
                CASE
                    WHEN @par_currency = 'EX' THEN ISNULL(epc.conceptvalueex, 0)
                    ELSE ISNULL(epc.conceptvaluelo, 0)
                END
            ) AS importe
        FROM pr_employeepayrollconcept epc
            INNER JOIN PersonasSel ps ON ps.person = epc.person
        WHERE epc.company = @par_company
          AND epc.payrolltype = @par_payrolltype
          AND epc.processtype = @par_processtype
          AND epc.concept = @par_concept
          AND epc.prperiod = @par_period
        GROUP BY epc.person
        HAVING ROUND(SUM(
            CASE
                WHEN @par_currency = 'EX' THEN ISNULL(epc.conceptvalueex, 0)
                ELSE ISNULL(epc.conceptvaluelo, 0)
            END
        ), 2) > 0
    ),
    DetalleBase AS (
        SELECT
            e.person,
            CASE
                /* Interbancaria: CCI solo dígitos, exactamente 20 (SAN o SalaryAccount). */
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
            CASE
                WHEN LTRIM(RTRIM(ISNULL(pdt.PDT, ''))) IN ('01', '1') THEN 'DNI'
                WHEN LTRIM(RTRIM(ISNULL(pdt.PDT, ''))) IN ('06', '6') THEN 'RUC'
                WHEN LTRIM(RTRIM(ISNULL(pdt.PDT, ''))) IN ('07', '7') THEN 'PAS'
                WHEN LTRIM(RTRIM(ISNULL(pdt.PDT, ''))) IN ('03', '3', '04', '4') THEN 'CE'
                ELSE 'DNI'
            END AS tipodoc_corp,
            p.importe
        FROM PR_Employee e
            INNER JOIN SY_Person sp ON sp.person = e.person
            INNER JOIN pr_mapping m ON m.company = e.company
            INNER JOIN Pagos p ON p.person = e.person
            INNER JOIN PersonasSel ps ON ps.person = e.person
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
        WHERE e.company = @par_company
          AND e.payrolltype = @par_payrolltype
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
        person,
        cuenta,
        tipocuenta,
        tipodocumento,
        numerodocumento,
        nombre,
        refbeneficiario,
        refempresa,
        tipodoc_corp,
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
    INTO #Detalle
    FROM DetalleBase
    WHERE LTRIM(RTRIM(ISNULL(cuenta, ''))) <> ''
      AND ROUND(ISNULL(importe, 0), 2) > 0;

    SELECT @total_reg = COUNT(*) FROM #Detalle;
    SELECT @monto_total = ISNULL(SUM(importe), 0) FROM #Detalle;

    /*
        Checksum BCP (pos. 99-113): suma numérica de la parte útil de cada cuenta.
        Cuenta empresa: RIGHT(cuenta, LEN(cuenta) - 3).
        Cuentas empleado tipo A/M/C: RIGHT(cuenta, LEN(cuenta) - 3).
        Otros tipos: RIGHT(cuenta, 10).
    */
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
    FROM #Detalle;

    /* Flag solo existe en hm_globaltec; en el resto de BD se mantiene el formato estándar. */
    IF COL_LENGTH('dbo.SY_Company', 'FlagBcpCorporativo') IS NOT NULL
    BEGIN
        SET @sql_flag = N'
            SELECT @out = UPPER(LEFT(LTRIM(RTRIM(ISNULL(FlagBcpCorporativo, ''N''))), 1))
            FROM SY_Company
            WHERE Company = @cia';
        EXEC sp_executesql
            @sql_flag,
            N'@cia VARCHAR(10), @out CHAR(1) OUTPUT',
            @cia = @par_company,
            @out = @bcp_corporativo OUTPUT;
    END
    IF ISNULL(@bcp_corporativo, 'N') NOT IN ('Y', 'S', '1')
        SET @bcp_corporativo = 'N';
    SET @moneda_corp = CASE WHEN @par_currency = 'EX' THEN 'US' ELSE 'S/' END;

    IF @bcp_corporativo = 'Y'
    BEGIN
        SET @linea_cabecera =
            '#1H' +
            @tipo_cta_origen +
            LEFT(ISNULL(@cuenta_origen, '') + REPLICATE(' ', 20), 20) +
            @moneda_corp +
            RIGHT(REPLICATE('0', 15) + CAST(CAST(ROUND(ISNULL(@monto_total, 0) * 100, 0) AS BIGINT) AS VARCHAR(20)), 15) +
            REPLACE(CONVERT(VARCHAR(10), @par_paydate, 103), '/', '') +
            LEFT(ISNULL(@par_referencia, '') + REPLICATE(' ', 20), 20) +
            RIGHT(REPLICATE('0', 21) + CAST(ISNULL(@total_reg, 0) AS VARCHAR(20)), 21) +
            '1' +
            REPLICATE(' ', 15) +
            '1';

        SELECT orden, linea_txt
        FROM (
            SELECT 0 AS orden, @linea_cabecera AS linea_txt
            UNION ALL
            SELECT
                ROW_NUMBER() OVER (ORDER BY nombre, person) AS orden,
                ' ' +
                '2' +
                tipocuenta +
                LEFT(cuenta + REPLICATE(' ', 20), 20) +
                LEFT(UPPER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(nombre, '   ', ' '), '  ', ' '), '  ', ' ')))) + REPLICATE(' ', 40), 40) +
                @moneda_corp +
                RIGHT(REPLICATE('0', 15) + CAST(CAST(ROUND(ISNULL(importe, 0) * 100, 0) AS BIGINT) AS VARCHAR(20)), 15) +
                REPLICATE(' ', 40) +
                '0' +
                LEFT(tipodoc_corp + REPLICATE(' ', 3), 3) +
                LEFT(LTRIM(RTRIM(ISNULL(numerodocumento, ''))) + REPLICATE(' ', 12), 12) +
                '1' AS linea_txt
            FROM #Detalle
        ) AS lineas
        ORDER BY orden;
        RETURN;
    END

    SET @linea_cabecera =
        '1' +
        RIGHT(REPLICATE('0', 6) + CAST(@total_reg AS VARCHAR(10)), 6) +
        CONVERT(VARCHAR(8), @par_paydate, 112) +
        LEFT(ISNULL(@tipo_proceso, '1'), 1) +
        LEFT(ISNULL(@tipo_cta_origen, 'C'), 1) +
        LEFT(ISNULL(@moneda_txt, '0001') + '0001', 4) +
        LEFT(ISNULL(@cuenta_origen, '') + REPLICATE(' ', 20), 20) +
        RIGHT(REPLICATE('0', 14) + CAST(CAST(ROUND(ISNULL(@monto_total, 0), 2, 0) AS BIGINT) AS VARCHAR(20)), 14) +
        '.' +
        RIGHT(
            '00' + CAST(
                ABS(
                    CAST(ROUND(ISNULL(@monto_total, 0) * 100, 0) AS BIGINT) -
                    CAST(ROUND(ISNULL(@monto_total, 0), 2, 0) AS BIGINT) * 100
                ) AS VARCHAR(3)
            ),
            2
        ) +
        LEFT(ISNULL(@ref_planilla, '') + REPLICATE(' ', 40), 40) +
        RIGHT(REPLICATE('0', 15) + CAST(ISNULL(@checksum, 0) AS VARCHAR(20)), 15);

    /* Evita cabeceras corridas (p.ej. len 114 con dígito extra antes de la fecha). */
    IF LEN(@linea_cabecera) <> 113
       OR SUBSTRING(@linea_cabecera, 8, 2) NOT LIKE '2[0-9]'
       OR SUBSTRING(@linea_cabecera, 17, 1) NOT IN ('C', 'M')
    BEGIN
        RAISERROR(
            'Cabecera Telecrédito BCP inválida (len/fecha/tipo cta). No se genera el TXT.',
            16,
            1
        );
        RETURN;
    END;

    SELECT orden, linea_txt
    FROM (
        SELECT 0 AS orden, @linea_cabecera AS linea_txt
        UNION ALL
        SELECT
            ROW_NUMBER() OVER (ORDER BY nombre, person) AS orden,
            '2' +
            tipocuenta +
            LEFT(cuenta + REPLICATE(' ', 20), 20) +
            tipodocumento +
            LEFT(numerodocumento + REPLICATE(' ', 12), 12) +
            '   ' +
            LEFT(nombre + REPLICATE(' ', 75), 75) +
            LEFT(refbeneficiario + REPLICATE(' ', 40), 40) +
            LEFT(refempresa + REPLICATE(' ', 20), 20) +
            @moneda_txt +
            importe_fmt +
            'S' AS linea_txt
        FROM #Detalle
    ) AS lineas
    ORDER BY orden;
END
GO
