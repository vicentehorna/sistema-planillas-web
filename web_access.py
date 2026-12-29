"""
Permisos de acceso web (perfiles de menú).
Migración suave: sin asignación / sin tablas → unrestricted (ve todo).
"""
from __future__ import annotations

import logging
from typing import Any, Iterable, Optional

# endpoint Flask -> menu_code
ENDPOINT_MENU_MAP = {
    'dashboard': 'alertas',
    'empresas_page': 'empresas',
    'conceptos_page': 'conceptos',
    'tipos_planilla_page': 'tipos_planilla',
    'formulas_page': 'formulas',
    'usuarios_empresa_page': 'usuarios_empresa',
    'comparar_planillas_page': 'comparar_planillas',
    'comparar_planillas_resultado_page': 'comparar_planillas',
    'perfiles_acceso_page': 'perfiles_acceso',
    'asignar_perfiles_page': 'asignar_perfiles',
    'receta_page': 'receta',
    'cuentas_bancarias_page': 'cuentas_bancarias',
    'afps_page': 'afps',
    'cargos_page': 'cargos',
    'motivos_cese_page': 'motivos_cese',
    'centros_costo_page': 'centros_costo',
    'companias_branding_page': 'companias_branding',
    'tipos_documento_page': 'tipos_documento',
    'unidades_page': 'unidades',
    'parametros_page': 'parametros',
    'horas_trabajadas_page': 'horas_trabajadas',
    'usuarios_page': 'usuarios',
    'trabajadores_page': 'trabajadores',
    'trabajadores_editar': 'trabajadores',
    'asignacion_conceptos_page': 'asignacion_conceptos',
    'registro_vacaciones_page': 'registro_vacaciones',
    'registro_descansos_medicos_page': 'registro_descansos_medicos',
    'plantillas_importacion_page': 'plantillas_importacion',
    'api_plantillas_importacion_listado': 'plantillas_importacion',
    'api_plantillas_importacion_obtener': 'plantillas_importacion',
    'api_plantillas_importacion_guardar': 'plantillas_importacion',
    'api_plantillas_importacion_replicar': 'plantillas_importacion',
    'api_plantillas_importacion_eliminar': 'plantillas_importacion',
    'api_plantillas_importacion_conceptos': 'plantillas_importacion',
    'importacion_conceptos_page': 'importacion_conceptos',
    'aperturar_periodos_page': 'aperturar_periodos',
    'aperturar_periodos_masivo_page': 'aperturar_periodos_masivo',
    'api_aperturar_periodos_masivo_listado': 'aperturar_periodos_masivo',
    'api_aperturar_periodos_masivo_aperturar': 'aperturar_periodos_masivo',
    'control_prestamos_page': 'control_prestamos',
    'reporte_prestamos_page': 'reporte_prestamos',
    'api_reporte_prestamos_detallado': 'reporte_prestamos',
    'procesar_planilla_page': 'procesar_planilla',
    'procesar_planilla_masivo_page': 'procesar_planilla_masivo',
    'reporte_log_calculo_page': 'log_calculo',
    'plame_archivo14_page': 'plame_archivo_14',
    'plame_config_14_page': 'plame_config_14',
    'api_plame_config_14_obtener': 'plame_config_14',
    'api_plame_config_14_guardar': 'plame_config_14',
    'api_plame_config_14_replicar': 'plame_config_14',
    'plame_archivo14_masivo_page': 'plame_archivo_14_masivo',
    'plame_archivo15_page': 'plame_archivo_15',
    'plame_archivo15_masivo_page': 'plame_archivo_15_masivo',
    'plame_archivo18_page': 'plame_archivo_18',
    'plame_archivo18_masivo_page': 'plame_archivo_18_masivo',
    'plame_archivo26_page': 'plame_archivo_26',
    'plame_archivo26_masivo_page': 'plame_archivo_26_masivo',
    'plame_archivos_7_20_page': 'plame_archivos_4ta',
    'plame_por_trabajador_page': 'plame_por_trabajador',
    'plame_tregistro_page': 'plame_tregistro',
    'plame_validar_page': 'plame_validar',
    'tregistro_importar_page': 'tregistro_importar',
    'mef_interface_mccp_page': 'mef_interface_mccp',
    'api_mef_interface_mccp_listado': 'mef_interface_mccp',
    'api_mef_interface_mccp_generar_txt': 'mef_interface_mccp',
    'legajo_digital_page': 'legajo_digital',
    'api_legajo_digital_secciones': 'legajo_digital',
    'api_legajo_digital_trabajadores': 'legajo_digital',
    'api_legajo_digital_trabajador': 'legajo_digital',
    'api_legajo_digital_documentos': 'legajo_digital',
    'api_legajo_digital_adjuntar': 'legajo_digital',
    'api_legajo_digital_archivo': 'legajo_digital',
    'api_legajo_digital_eliminar': 'legajo_digital',
    'declaracion_afp_page': 'afpnet',
    'declaracion_afp_masivo_page': 'afpnet_masivo',
    'control_pagos_afp_page': 'control_pagos_afp',
    'consulta_cuspp_masiva_page': 'consulta_cuspp_masiva',
    'api_consulta_cuspp_listado': 'consulta_cuspp_masiva',
    'api_consulta_cuspp_generar_xlsx': 'consulta_cuspp_masiva',
    'api_consulta_cuspp_importar': 'consulta_cuspp_masiva',
    'api_consulta_cuspp_periodo_default': 'consulta_cuspp_masiva',
    'api_consulta_cuspp_actualizar_comision': 'consulta_cuspp_masiva',
    'pago_haberes_telecredito_page': 'pago_telecredito',
    'pago_haberes_pago_unidad_page': 'pago_por_unidad',
    'pago_haberes_interbank_page': 'pago_interbank',
    'pago_haberes_bbva_page': 'pago_continental',
    'pago_haberes_banbif_page': 'pago_banbif',
    'pago_haberes_scotiabank_page': 'pago_scotiabank',
    'api_pago_haberes_scotiabank_listado': 'pago_scotiabank',
    'api_pago_haberes_scotiabank_generar_txt': 'pago_scotiabank',
    'configurar_conceptos_5ta_page': 'configurar_conceptos_5ta',
    'certificado_quinta_page': 'certificado_quinta',
    'calculo_quinta_trabajador_page': 'calculo_quinta_trabajador',
    'certificado_trabajo_page': 'certificado_trabajo',
    'certificado_retiro_cts_page': 'certificado_retiro_cts',
    'formato_liquidacion_page': 'formato_liquidacion',
    'mapa_conceptos_liquidacion_page': 'mapa_conceptos_liquidacion',
    'api_mapa_conceptos_liquidacion': 'mapa_conceptos_liquidacion',
    'formato_cts_page': 'formato_cts',
    'get_lista_formato_cts': 'formato_cts',
    'api_formato_cts_fecha_pago': 'formato_cts',
    'preview_formato_cts': 'formato_cts',
    'procesar_formatos_cts_masivo': 'formato_cts',
    'descargar_zip_formatos_cts': 'formato_cts',
    'enviar_formatos_cts_masivo': 'formato_cts',
    'reporte_detalle_cts_page': 'reporte_detalle_cts',
    'api_reporte_detalle_cts': 'reporte_detalle_cts',
    'reporte_detalle_grati_page': 'reporte_detalle_grati',
    'api_reporte_detalle_grati': 'reporte_detalle_grati',
    'get_lista_detalle_grati': 'reporte_detalle_grati',
    'telecredito_cts_page': 'telecredito_cts',
    'api_telecredito_cts_listado': 'telecredito_cts',
    'api_telecredito_cts_generar_txt': 'telecredito_cts',
    'continental_cts_page': 'continental_cts',
    'api_continental_cts_listado': 'continental_cts',
    'api_continental_cts_generar_txt': 'continental_cts',
    'banbif_cts_page': 'banbif_cts',
    'api_banbif_cts_listado': 'banbif_cts',
    'api_banbif_cts_generar_txt': 'banbif_cts',
    'interbank_cts_page': 'interbank_cts',
    'api_interbank_cts_listado': 'interbank_cts',
    'api_interbank_cts_generar_txt': 'interbank_cts',
    'scotiabank_cts_page': 'scotiabank_cts',
    'api_scotiabank_cts_listado': 'scotiabank_cts',
    'api_scotiabank_cts_generar_txt': 'scotiabank_cts',
    'plantilla_apertura_cts_page': 'plantilla_apertura_cts',
    'api_plantilla_apertura_cts_listado': 'plantilla_apertura_cts',
    'api_plantilla_apertura_cts_excel': 'plantilla_apertura_cts',
    'cts_pago_por_unidad_page': 'cts_pago_por_unidad',
    'api_cts_pago_unidad_unidades': 'cts_pago_por_unidad',
    'api_cts_pago_unidad_listado': 'cts_pago_por_unidad',
    'api_cts_pago_unidad_generar_zip': 'cts_pago_por_unidad',
    'asientos_cuentas_contables_page': 'asientos_cuentas_contables',
    'tareo_tipo_dia_page': 'tareo_tipo_dia',
    'tareo_registro_page': 'tareo_registro',
    'tareo_registro_edit_page': 'tareo_registro',
    'tareo_reporte_resumen_page': 'tareo_reporte_resumen',
    'tareo_reporte_detalle_page': 'tareo_reporte_detalle',
    'tareo_asignacion_page': 'tareo_asignacion',
    'tareo_ng_importar_page': 'tareo_ng_importar',
    'tareo_ng_reporte_page': 'tareo_ng_reporte',
    'tareo_ng_reporte_detalle_page': 'tareo_ng_reporte_detalle',
    'tareo_ng_asignacion_page': 'tareo_ng_asignacion',
    'asientos_distribucion_porcentual_page': 'asientos_distribucion_porcentual',

    'asientos_configurar_conceptos_page': 'asientos_configurar_conceptos',
    'asientos_reporte_contable_page': 'asientos_reporte_contable',
    'asientos_generar_voucher_page': 'asientos_generar_voucher',
    'asientos_interfaz_page': 'asientos_interfaz',
    'registro_contratos_page': 'registro_contratos',
    'reporte_contratos_page': 'reporte_contratos',
    'generar_contratos_page': 'generar_contratos',
    'reporte_vacaciones_detalle_page': 'reporte_vacaciones_detalle',
    'reporte_saldo_vacaciones_page': 'reporte_saldo_vacaciones',
    'reporte_saldo_vacaciones_consolidado_page': 'reporte_saldo_vacaciones_consolidado',
    'reporte_saldo_vacaciones_consolidado_post': 'reporte_saldo_vacaciones_consolidado',
    'reporte_formato_vacaciones_page': 'reporte_formato_vacaciones',
    'get_lista_formato_vacaciones': 'reporte_formato_vacaciones',
    'preview_formato_vacaciones': 'reporte_formato_vacaciones',
    'descargar_zip_formato_vacaciones': 'reporte_formato_vacaciones',
    'reporte_descansos_medicos_detalle_page': 'reporte_descansos_detalle',
    'reporte_subsidios_page': 'reporte_subsidios',
    'api_reporte_subsidios': 'reporte_subsidios',
    'reporte_resumen_total': 'reporte_resumen_total',
    'reporte_planilla_vertical_page': 'reporte_planilla_vertical',
    'reporte_planilla_consolidada_page': 'reporte_planilla_consolidada',
    'reporte_asignacion_conceptos_page': 'reporte_asignacion_conceptos',
    'reporte_asignacion_conceptos_post': 'reporte_asignacion_conceptos',
    'reporte_planilla_todas_planillas_page': 'reporte_planilla_todas_planillas',
    'reporte_planilla_todas_planillas_post': 'reporte_planilla_todas_planillas',
    'reporte_consolidado_provisiones_page': 'reporte_consolidado_provisiones',
    'reporte_consolidado_provisiones_post': 'reporte_consolidado_provisiones',
    # periodos-provisiones es /api/selectores (compartido; p.ej. Asignación Conceptos)
    'reporte_listado_pagos_page': 'reporte_listado_pagos',
    'reporte_liquidaciones': 'reporte_promedio_liquidaciones',
    'reporte_planilla_por_conceptos_page': 'reporte_planilla_por_conceptos',
    'reporte_planilla_anual_trabajador_page': 'reporte_planilla_anual_trabajador',
    'reporte_planilla_anual_concepto_page': 'reporte_planilla_anual_concepto',
    'reporte_trabajadores_page': 'reporte_trabajadores',
    'api_reporte_lista_trabajadores': 'reporte_trabajadores',
    'reporte_trabajadores_masivo_page': 'reporte_trabajadores_masivo',
    'api_reporte_lista_trabajadores_masivo': 'reporte_trabajadores_masivo',
    'reporte_envio_boletas_page': 'reporte_envio_boletas',
    'api_reporte_envio_boletas': 'reporte_envio_boletas',
    'reporte_contratistas_page': 'reporte_contratistas',
    'reporte_contratistas_post': 'reporte_contratistas',
    'api_reporte_planilla_anual_concepto': 'reporte_planilla_anual_concepto',
    'generar_boletas_page': 'generar_boletas',
    'get_lista_boletas': 'generar_boletas',
    'preview_boleta': 'generar_boletas',
    'procesar_boletas_masivo': 'generar_boletas',
    'descargar_zip_boletas': 'generar_boletas',
    'enviar_boletas_masivo': 'generar_boletas',
    'subir_boletas_portal': 'generar_boletas',
    'formato_utilidades_page': 'formato_utilidades',
}

# Prefijos de API / path -> menu_code (el más específico gana por longitud)
PATH_PREFIX_MENU_MAP = {
    '/api/perfiles-acceso/usuarios': 'asignar_perfiles',
    '/api/perfiles-acceso': 'perfiles_acceso',
    '/perfiles-acceso': 'perfiles_acceso',
    '/asignar-perfiles': 'asignar_perfiles',
    '/api/trabajadores': 'trabajadores',
    '/trabajadores': 'trabajadores',
    '/api/vacaciones': 'registro_vacaciones',
    '/registro-vacaciones': 'registro_vacaciones',
    '/api/descansos': 'registro_descansos_medicos',
    '/registro-descansos-medicos': 'registro_descansos_medicos',
    '/api/asignacion': 'asignacion_conceptos',
    '/asignacion-conceptos': 'asignacion_conceptos',
    '/api/empresas': 'empresas',
    '/empresas': 'empresas',
    '/api/conceptos': 'conceptos',
    '/conceptos': 'conceptos',
    '/api/formulas': 'formulas',
    '/formulas': 'formulas',
    '/api/usuarios-empresa': 'usuarios_empresa',
    '/usuarios-empresa': 'usuarios_empresa',
    '/api/usuarios': 'usuarios',
    '/usuarios': 'usuarios',
    '/api/cargos': 'cargos',
    '/cargos': 'cargos',
    '/api/motivos-cese': 'motivos_cese',
    '/motivos-cese': 'motivos_cese',
    '/api/parametros': 'parametros',
    '/parametros': 'parametros',
    '/api/horas-trabajadas': 'horas_trabajadas',
    '/horas-trabajadas': 'horas_trabajadas',
    '/api/afps': 'afps',
    '/afps': 'afps',
    '/api/centros-costo': 'centros_costo',
    '/centros-costo': 'centros_costo',
    '/api/companias-branding': 'companias_branding',
    '/companias-branding': 'companias_branding',
    '/api/asientos/cuentas-contables': 'asientos_cuentas_contables',
    '/asientos/cuentas-contables': 'asientos_cuentas_contables',
    '/api/tareo/tipos-dia': 'tareo_tipo_dia',
    '/tareo/tipo-dia': 'tareo_tipo_dia',
    '/api/tareo/registro': 'tareo_registro',
    '/tareo/registro': 'tareo_registro',
    '/api/tareo/reporte-resumen': 'tareo_reporte_resumen',
    '/tareo/reporte-resumen': 'tareo_reporte_resumen',
    '/api/tareo/reporte-detalle': 'tareo_reporte_detalle',
    '/tareo/reporte-detalle': 'tareo_reporte_detalle',
    '/api/tareo/asignacion': 'tareo_asignacion',
    '/tareo/asignacion': 'tareo_asignacion',
    '/api/tareo-ng/importar': 'tareo_ng_importar',
    '/tareo-ng/importar': 'tareo_ng_importar',
    '/api/tareo-ng/reporte': 'tareo_ng_reporte',
    '/tareo-ng/reporte': 'tareo_ng_reporte',
    '/api/tareo-ng/reporte-detalle': 'tareo_ng_reporte_detalle',
    '/tareo-ng/reporte-detalle': 'tareo_ng_reporte_detalle',
    '/api/tareo-ng/asignacion': 'tareo_ng_asignacion',
    '/tareo-ng/asignacion': 'tareo_ng_asignacion',
    '/api/asientos/distribucion-porcentual': 'asientos_distribucion_porcentual',

    '/asientos/distribucion-porcentual': 'asientos_distribucion_porcentual',
    '/api/asientos/configurar-conceptos': 'asientos_configurar_conceptos',
    '/asientos/configurar-conceptos': 'asientos_configurar_conceptos',
    '/api/asientos/generar-voucher': 'asientos_generar_voucher',
    '/asientos/generar-voucher': 'asientos_generar_voucher',
    '/api/asientos/reporte-contable': 'asientos_reporte_contable',
    '/asientos/reporte-contable': 'asientos_reporte_contable',
    '/api/configura5ta': 'configurar_conceptos_5ta',
    '/impuesto_renta/configurar_conceptos_5ta': 'configurar_conceptos_5ta',
    '/api/asientos': 'asientos_interfaz',
    '/asientos': 'asientos_interfaz',
    '/api/contratos': 'generar_contratos',
    '/generar-contratos': 'generar_contratos',
    '/registro-contratos': 'registro_contratos',
    '/reporte-contratos': 'reporte_contratos',
    '/api/receta': 'receta',
    '/receta': 'receta',
    '/reporte-vacaciones-detalle': 'reporte_vacaciones_detalle',
    '/reporte-saldo-vacaciones': 'reporte_saldo_vacaciones',
    '/reporte-saldo-vacaciones-consolidado': 'reporte_saldo_vacaciones_consolidado',
    '/reporte_saldo_vacaciones_consolidado': 'reporte_saldo_vacaciones_consolidado',
    '/reporte-asignacion-conceptos': 'reporte_asignacion_conceptos',
    '/reporte_asignacion_conceptos': 'reporte_asignacion_conceptos',
    '/reporte-formato-vacaciones': 'reporte_formato_vacaciones',
    '/get_lista_formato_vacaciones': 'reporte_formato_vacaciones',
    '/preview_formato_vacaciones': 'reporte_formato_vacaciones',
    '/descargar_zip_formato_vacaciones': 'reporte_formato_vacaciones',
    '/reporte-descansos-medicos-detalle': 'reporte_descansos_detalle',
    '/reporte-subsidios': 'reporte_subsidios',
    '/api/reportes/subsidios': 'reporte_subsidios',
    '/api/afp': 'afpnet',
    '/afp/consulta-cuspp': 'consulta_cuspp_masiva',
    '/api/consulta-cuspp': 'consulta_cuspp_masiva',
    '/afp/': 'afpnet',
    '/api/declaracion-afp-masivo': 'afpnet_masivo',
    '/afp/declaracion-masivo': 'afpnet_masivo',
    '/api/aperturar-periodos-masivo': 'aperturar_periodos_masivo',
    '/aperturar-periodos-masivo': 'aperturar_periodos_masivo',
    '/api/reportes/prestamos-detallado': 'reporte_prestamos',
    '/reporte-prestamos': 'reporte_prestamos',
    '/control-prestamos': 'control_prestamos',
    '/api/prestamos': 'control_prestamos',
    '/api/plame/por-trabajador': 'plame_por_trabajador',
    '/plame/por-trabajador': 'plame_por_trabajador',
    '/api/plame/config-14': 'plame_config_14',
    '/plame/config-14': 'plame_config_14',
    '/api/plame/archivo-14-masivo': 'plame_archivo_14_masivo',
    '/plame/archivo-14-masivo': 'plame_archivo_14_masivo',
    '/api/plame/archivo-15-masivo': 'plame_archivo_15_masivo',
    '/plame/archivo-15-masivo': 'plame_archivo_15_masivo',
    '/api/plame/archivo-18-masivo': 'plame_archivo_18_masivo',
    '/plame/archivo-18-masivo': 'plame_archivo_18_masivo',
    '/api/plame/archivo-26-masivo': 'plame_archivo_26_masivo',
    '/plame/archivo-26-masivo': 'plame_archivo_26_masivo',
    '/plame/': 'plame_validar',
    '/api/mef/interface-mccp': 'mef_interface_mccp',
    '/mef/interface-mccp': 'mef_interface_mccp',
    '/api/rrhh/legajo-digital': 'legajo_digital',
    '/rrhh/legajo-digital': 'legajo_digital',
    '/api/plantillas-importacion': 'plantillas_importacion',
    '/carga-masiva/plantillas-importacion': 'plantillas_importacion',
    '/carga-masiva/': 'importacion_conceptos',
    '/api/carga-masiva': 'importacion_conceptos',
    '/api/reportes/planilla-anual-trabajador': 'reporte_planilla_anual_trabajador',
    '/reporte-planilla-anual-trabajador': 'reporte_planilla_anual_trabajador',
    '/api/reportes/planilla-anual-concepto': 'reporte_planilla_anual_concepto',
    '/reporte-planilla-anual-concepto': 'reporte_planilla_anual_concepto',
    '/reporte_planilla_todas_planillas': 'reporte_planilla_todas_planillas',
    '/reporte-planilla-todas-planillas': 'reporte_planilla_todas_planillas',
    '/api/selectores/procesos-todas-planillas': 'reporte_planilla_todas_planillas',
    '/api/selectores/periodos-todas-planillas': 'reporte_planilla_todas_planillas',
    '/api/reportes/lista-trabajadores': 'reporte_trabajadores',
    '/reporte-trabajadores': 'reporte_trabajadores',
    '/api/reportes/lista-trabajadores-masivo': 'reporte_trabajadores_masivo',
    '/reporte-trabajadores-masivo': 'reporte_trabajadores_masivo',
    '/api/reportes/envio-boletas': 'reporte_envio_boletas',
    '/reporte-envio-boletas': 'reporte_envio_boletas',
    '/generar_boletas': 'generar_boletas',
    '/get_lista_boletas': 'generar_boletas',
    '/preview_boleta': 'generar_boletas',
    '/procesar_boletas_masivo': 'generar_boletas',
    '/descargar_zip_boletas': 'generar_boletas',
    '/enviar_boletas_masivo': 'generar_boletas',
    '/subir_boletas_portal': 'generar_boletas',
    '/api/liquidaciones/mapa-conceptos': 'mapa_conceptos_liquidacion',
    '/liquidaciones/mapa_conceptos_liquidacion': 'mapa_conceptos_liquidacion',
    '/pago-haberes/scotiabank': 'pago_scotiabank',
    '/api/pago-haberes/scotiabank': 'pago_scotiabank',
    '/pago-haberes/pago-unidad': 'pago_por_unidad',
    '/api/pago-haberes/pago-unidad': 'pago_por_unidad',
    '/cts/pago-unidad': 'cts_pago_por_unidad',
    '/api/cts/pago-unidad': 'cts_pago_por_unidad',
}

ALWAYS_ALLOWED_ENDPOINTS = {
    None,
    'static',
    'login',
    'logout',
    'change_password',
    'api_companias',
}


def default_access_state() -> dict:
    return {
        'unrestricted': True,
        'web_admin': False,
        'profilecode': None,
        'menus': [],
    }


def _load_user_web_access_from_tables(cursor, userid: str) -> Optional[dict]:
    """
    Fallback cuando no hay permiso EXECUTE sobre el SP (p. ej. hm_sgp):
    lee WEB_UserAccessProfile / WEB_AccessProfile / WEB_AccessProfileMenu.
    None → tablas ausentes (caller trata como unrestricted).
    """
    cursor.execute(
        """
        SELECT 1
        WHERE OBJECT_ID('dbo.WEB_UserAccessProfile', 'U') IS NOT NULL
          AND OBJECT_ID('dbo.WEB_AccessProfile', 'U') IS NOT NULL
          AND OBJECT_ID('dbo.WEB_AccessProfileMenu', 'U') IS NOT NULL
          AND OBJECT_ID('dbo.WEB_MenuOption', 'U') IS NOT NULL
        """
    )
    if not cursor.fetchone():
        return None

    cursor.execute(
        """
        SELECT
            uap.ProfileCode,
            ISNULL(ap.FlagAdmin, 'N') AS FlagAdmin
        FROM WEB_UserAccessProfile uap (NOLOCK)
        INNER JOIN WEB_AccessProfile ap (NOLOCK)
            ON ap.ProfileCode = uap.ProfileCode
           AND ap.Status = 'A'
        WHERE uap.UserID = ?
        """,
        (userid,),
    )
    row = cursor.fetchone()
    if not row:
        return {
            'unrestricted': True,
            'web_admin': False,
            'profilecode': None,
            'menus': [],
        }

    profilecode = str(row[0] or '').strip() or None
    flagadmin = str(row[1] or 'N').strip().upper()
    if flagadmin == 'Y':
        cursor.execute(
            """
            SELECT m.MenuCode
            FROM WEB_MenuOption m (NOLOCK)
            WHERE m.Status = 'A'
            ORDER BY m.SortOrder
            """
        )
        menus = [str(r[0]).strip() for r in cursor.fetchall() if r and r[0]]
        return {
            'unrestricted': False,
            'web_admin': True,
            'profilecode': profilecode,
            'menus': menus,
        }

    cursor.execute(
        """
        SELECT pm.MenuCode
        FROM WEB_AccessProfileMenu pm (NOLOCK)
        INNER JOIN WEB_MenuOption m (NOLOCK)
            ON m.MenuCode = pm.MenuCode
           AND m.Status = 'A'
        WHERE pm.ProfileCode = ?
        ORDER BY m.SortOrder
        """,
        (profilecode,),
    )
    menus = [str(r[0]).strip() for r in cursor.fetchall() if r and r[0]]
    return {
        'unrestricted': False,
        'web_admin': False,
        'profilecode': profilecode,
        'menus': menus,
    }


def load_user_web_access(userid: str, get_connection, dicts_multi=None) -> dict:
    """
    Carga permisos desde SP. Si falla EXECUTE/tablas ausentes → fallback SELECT o unrestricted.
    """
    state = default_access_state()
    userid = (userid or '').strip()
    if not userid:
        return state

    conn = None
    try:
        conn = get_connection()
        cursor = conn.cursor()
        try:
            cursor.execute(
                "EXEC sp_web_obtener_menus_usuario_web @userid=?",
                (userid,),
            )

            # Resultset 1: flags
            cols1 = [str(c[0]).lower() for c in (cursor.description or [])]
            row1 = cursor.fetchone()
            flags = {}
            if row1 and cols1:
                flags = {cols1[i]: row1[i] for i in range(len(cols1))}

            menus: list[str] = []
            if cursor.nextset():
                cols2 = [str(c[0]).lower() for c in (cursor.description or [])]
                while True:
                    row = cursor.fetchone()
                    if row is None:
                        break
                    rd = {cols2[i]: row[i] for i in range(len(cols2))} if cols2 else {}
                    code = str(rd.get('menucode') or '').strip()
                    if code:
                        menus.append(code)

            unrestricted = int(flags.get('unrestricted') or 0) == 1
            web_admin = int(flags.get('web_admin') or 0) == 1
            profilecode = flags.get('profilecode')
            profilecode = str(profilecode).strip() if profilecode else None

            return {
                'unrestricted': unrestricted,
                'web_admin': web_admin,
                'profilecode': profilecode,
                'menus': menus,
            }
        except Exception as sp_err:
            # hm_sgp (y similares): web puede SELECT tablas pero no EXECUTE SPs.
            logging.warning(
                "load_user_web_access SP falló userid=%s; intento tablas. err=%s",
                userid,
                sp_err,
            )
            fallback = _load_user_web_access_from_tables(cursor, userid)
            if fallback is not None:
                return fallback
            raise
    except Exception:
        logging.exception("load_user_web_access userid=%s", userid)
        return default_access_state()
    finally:
        if conn:
            try:
                conn.close()
            except Exception:
                pass


def apply_access_to_session(session_obj, state: dict) -> None:
    session_obj['web_access_unrestricted'] = bool(state.get('unrestricted'))
    session_obj['web_admin'] = bool(state.get('web_admin'))
    session_obj['web_profilecode'] = state.get('profilecode')
    session_obj['web_menus'] = list(state.get('menus') or [])


def session_can_menu(session_obj, menu_code: str) -> bool:
    if bool(session_obj.get('web_access_unrestricted')):
        return True
    if bool(session_obj.get('web_admin')):
        return True
    code = (menu_code or '').strip()
    if not code:
        return True
    menus = session_obj.get('web_menus') or []
    return code in menus


def resolve_menu_for_request(endpoint: Optional[str], path: str) -> Optional[str]:
    """Devuelve menu_code requerido o None si no aplica enforcement."""
    if endpoint in ALWAYS_ALLOWED_ENDPOINTS:
        return None
    if endpoint and endpoint in ENDPOINT_MENU_MAP:
        return ENDPOINT_MENU_MAP[endpoint]

    path = path or ''
    # selectores genéricos: permitir (usados por muchas pantallas)
    if path.startswith('/api/selectores'):
        return None

    best = None
    best_len = -1
    for prefix, code in PATH_PREFIX_MENU_MAP.items():
        if path.startswith(prefix) and len(prefix) > best_len:
            best = code
            best_len = len(prefix)
    return best


def first_allowed_endpoint(session_obj) -> str:
    """Primera pantalla permitida para redirect."""
    if session_can_menu(session_obj, 'alertas'):
        return 'dashboard'
    menus = session_obj.get('web_menus') or []
    for ep, code in ENDPOINT_MENU_MAP.items():
        if code in menus:
            return ep
    return 'dashboard'
