/*
    SP_PR_CargaTareoMasivoNG — versión set-based para hm_servigen.
    Reemplaza el doble cursor legacy (fila x 31 días + EXEC dinámico +
    DELETE con CONVERT(RegisterDate) + SP_SY_ObjectSecuence_Edit por celda)
    que demoraba minutos y provocaba deadlocks (error 1205) en PR_REGISTERHOUR
    y SY_ObjectSecuence.

    Mantiene la lógica de negocio de Servigen:
      - @tareo = 'A': elimina el rango del periodo para las personas/sedes OK
                      e inserta masivamente con reserva única de correlativos.
      - @tareo = 'X': actualiza extrahour25 / extrahour35 / extrahour100.
      - @tareo = 'T': actualiza movilidad.
*/
CREATE OR ALTER PROCEDURE [dbo].[SP_PR_CargaTareoMasivoNG]
    @period VARCHAR(6),
    @cia    CHAR(4),
    @tareo  CHAR(1)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @cia_trim    VARCHAR(4) = LTRIM(RTRIM(@cia));
    DECLARE @fechainicio DATETIME;
    DECLARE @fechafin    DATETIME;

    SELECT TOP 1
        @fechainicio = CADateBegin,
        @fechafin    = CADateEnd
    FROM PR_Period WITH (NOLOCK)
    WHERE LTRIM(RTRIM(Company)) = @cia_trim
      AND glperiod = @period
    ORDER BY CASE WHEN PayRollType = 'BGT 000000000004' THEN 0 ELSE 1 END, PayRollType;

    IF @fechainicio IS NULL
    BEGIN
        SELECT TOP 1
            @fechainicio = CADateBegin,
            @fechafin    = CADateEnd
        FROM PR_Period WITH (NOLOCK)
        WHERE Company = 'BGT'
          AND PayRollType = 'BGT 000000000004'
          AND glperiod = @period;
    END

    IF @fechainicio IS NULL
    BEGIN
        RAISERROR('No se encontró periodo %s en PR_Period.', 16, 1, @period);
        RETURN;
    END

    IF @fechafin IS NULL
        SET @fechafin = DATEADD(DAY, 30, @fechainicio);

    UPDATE PR_TAREONG SET company = @cia;

    -- Calendario del periodo (hasta 31 días sin exceder @fechafin)
    CREATE TABLE #fechas (
        dia   VARCHAR(2) NOT NULL PRIMARY KEY,
        fecha DATETIME   NOT NULL
    );

    DECLARE @ini INT = 1;
    WHILE @ini <= 31
    BEGIN
        DECLARE @f DATETIME = DATEADD(DAY, @ini - 1, @fechainicio);
        IF @f <= @fechafin
        BEGIN
            INSERT INTO #fechas (dia, fecha)
            VALUES (RIGHT('0' + CONVERT(VARCHAR(2), @ini), 2), @f);
        END
        SET @ini = @ini + 1;
    END

    -- Filas válidas (Result = 'OK') con datos de persona, sede y planilla
    SELECT
        t.fila,
        LTRIM(RTRIM(t.person))                          AS person_raw,
        ISNULL(p_doc.Person, LTRIM(RTRIM(t.person)))    AS personid,
        ISNULL(p_id.Name, p_doc.Name)                   AS personname,
        ru.CostCenter                                   AS costcenter,
        ru.ReplicationUnit                              AS repunit,
        e.PayRollType                                   AS payrolltype,
        t.hour01, t.hour02, t.hour03, t.hour04, t.hour05, t.hour06, t.hour07, t.hour08,
        t.hour09, t.hour10, t.hour11, t.hour12, t.hour13, t.hour14, t.hour15, t.hour16,
        t.hour17, t.hour18, t.hour19, t.hour20, t.hour21, t.hour22, t.hour23, t.hour24,
        t.hour25, t.hour26, t.hour27, t.hour28, t.hour29, t.hour30, t.hour31
    INTO #origen
    FROM PR_TAREONG t WITH (NOLOCK)
    LEFT JOIN SY_ReplicationUnit ru WITH (NOLOCK)
        ON ru.Description = t.sede
    INNER JOIN PR_Employee e WITH (NOLOCK)
        ON e.Person = t.person
       AND LTRIM(RTRIM(e.Company)) = @cia_trim
    LEFT JOIN SY_Person p_doc WITH (NOLOCK)
        ON p_doc.DocumentNumber = t.person
    LEFT JOIN SY_Person p_id WITH (NOLOCK)
        ON p_id.Person = t.person
    WHERE t.result = 'OK';

    -- Despivotar hour01..hour31 en un solo paso
    SELECT
        o.fila,
        o.person_raw,
        o.personid,
        o.personname,
        o.costcenter,
        o.repunit,
        o.payrolltype,
        f.fecha,
        CASE
            WHEN TRY_CONVERT(NUMERIC(19, 4), LTRIM(RTRIM(v.valor))) IS NOT NULL THEN 'AS'
            ELSE LEFT(LTRIM(RTRIM(v.valor)), 5)
        END AS tipodia,
        CASE
            WHEN TRY_CONVERT(NUMERIC(19, 4), LTRIM(RTRIM(v.valor))) IS NOT NULL
                THEN TRY_CONVERT(NUMERIC(19, 4), LTRIM(RTRIM(v.valor)))
            WHEN LTRIM(RTRIM(v.valor)) = 'AS' THEN CONVERT(NUMERIC(19, 4), 8)
            WHEN LTRIM(RTRIM(v.valor)) IN ('FI','FJ','VC','DM','DO','FR','RT','DU','LCG','LSG')
                THEN CONVERT(NUMERIC(19, 4), 0)
            ELSE CONVERT(NUMERIC(19, 4), 0)
        END AS hourday
    INTO #celdas
    FROM #origen o
    CROSS APPLY (
        VALUES
            ('01', o.hour01), ('02', o.hour02), ('03', o.hour03), ('04', o.hour04),
            ('05', o.hour05), ('06', o.hour06), ('07', o.hour07), ('08', o.hour08),
            ('09', o.hour09), ('10', o.hour10), ('11', o.hour11), ('12', o.hour12),
            ('13', o.hour13), ('14', o.hour14), ('15', o.hour15), ('16', o.hour16),
            ('17', o.hour17), ('18', o.hour18), ('19', o.hour19), ('20', o.hour20),
            ('21', o.hour21), ('22', o.hour22), ('23', o.hour23), ('24', o.hour24),
            ('25', o.hour25), ('26', o.hour26), ('27', o.hour27), ('28', o.hour28),
            ('29', o.hour29), ('30', o.hour30), ('31', o.hour31)
    ) v(dia, valor)
    INNER JOIN #fechas f
        ON f.dia = v.dia
    WHERE NULLIF(LTRIM(RTRIM(ISNULL(v.valor, ''))), '') IS NOT NULL;

    IF @tareo = 'A'
    BEGIN
        -- 1) Eliminar registros previos del periodo para las personas/sedes a cargar
        DELETE RH
        FROM PR_REGISTERHOUR RH
        INNER JOIN (
            SELECT DISTINCT person_raw, personid, repunit
            FROM #origen
        ) o
            ON (RH.Person = o.person_raw OR RH.Person = o.personid)
           AND RH.ReplicationUnit = o.repunit
        WHERE LTRIM(RTRIM(RH.Company)) = @cia_trim
          AND RH.RegisterDate >= @fechainicio
          AND RH.RegisterDate < DATEADD(DAY, 1, @fechafin);

        -- 2) Reservar correlativos en bloque (una sola escritura a SY_ObjectSecuence)
        DECLARE @cnt INT = (SELECT COUNT(*) FROM #celdas);
        IF @cnt > 0
        BEGIN
            DECLARE @base BIGINT = 0;

            IF NOT EXISTS (
                SELECT 1
                FROM SY_ObjectSecuence WITH (UPDLOCK, HOLDLOCK)
                WHERE Object = 'PR_REGHOUR'
                  AND LTRIM(RTRIM(Company)) = @cia_trim
                  AND ReplicationUnit = 'LIMA'
            )
            BEGIN
                INSERT INTO SY_ObjectSecuence (Company, Object, ReplicationUnit, Secuence, XLastUser, XLastDate)
                VALUES (@cia_trim, 'PR_REGHOUR', 'LIMA', @cnt, 'MASIVO', GETDATE());
                SET @base = 0;
            END
            ELSE
            BEGIN
                UPDATE SY_ObjectSecuence WITH (UPDLOCK, HOLDLOCK)
                SET @base = ISNULL(Secuence, 0),
                    Secuence = ISNULL(Secuence, 0) + @cnt,
                    XLastUser = 'MASIVO',
                    XLastDate = GETDATE()
                WHERE Object = 'PR_REGHOUR'
                  AND LTRIM(RTRIM(Company)) = @cia_trim
                  AND ReplicationUnit = 'LIMA';
            END

            DECLARE @prefix VARCHAR(8) = LEFT('LIMA' + SPACE(3), 4) + LEFT(@cia_trim + SPACE(3), 4);

            INSERT INTO PR_REGISTERHOUR (
                Registerhour, Person, RegisterDate, RegisterType, CostCenter,
                Payrolltype, ReplicationUnit, hourday, extrahour25, extrahour35,
                extrahour100, Company, XLastuser, XLastDate, code, personname
            )
            SELECT
                @prefix + RIGHT(REPLICATE('0', 11) + CONVERT(VARCHAR(20), @base + ROW_NUMBER() OVER (ORDER BY fila, fecha)), 12),
                personid,
                fecha,
                tipodia,
                costcenter,
                payrolltype,
                repunit,
                hourday,
                CONVERT(NUMERIC(19, 4), 0),
                CONVERT(NUMERIC(19, 4), 0),
                CONVERT(NUMERIC(19, 4), 0),
                @cia,
                'MASIVO',
                GETDATE(),
                NULL,
                personname
            FROM #celdas;
        END
    END
    ELSE IF @tareo = 'X'
    BEGIN
        UPDATE RH
        SET RH.extrahour25  = CASE WHEN c.hourday <= 2 THEN c.hourday ELSE CONVERT(NUMERIC(19, 4), 2) END,
            RH.extrahour35  = CASE WHEN c.hourday > 2 THEN c.hourday - 2 ELSE CONVERT(NUMERIC(19, 4), 0) END,
            RH.extrahour100 = CONVERT(NUMERIC(19, 4), 0)
        FROM PR_REGISTERHOUR RH
        INNER JOIN #celdas c
            ON RH.Person = c.personid
           AND RH.ReplicationUnit = c.repunit
           AND RH.RegisterDate = c.fecha
        WHERE LTRIM(RTRIM(RH.Company)) = @cia_trim;
    END
    ELSE IF @tareo = 'T'
    BEGIN
        UPDATE RH
        SET RH.movilidad = c.hourday
        FROM PR_REGISTERHOUR RH
        INNER JOIN #celdas c
            ON RH.Person = c.personid
           AND RH.ReplicationUnit = c.repunit
           AND RH.RegisterDate = c.fecha
        WHERE LTRIM(RTRIM(RH.Company)) = @cia_trim;
    END
END
GO
