# Organización del código móvil

El punto de entrada es [`lib/main.dart`](../../lib/main.dart). La aplicación se compone en [`lib/app/`](../../lib/app/README.md). Las pantallas y sus componentes están en [`lib/presentation/`](../../lib/presentation/README.md), los contratos y reglas en [`lib/domain/`](../../lib/domain/README.md), SQLite y repositorios en [`lib/data/`](../../lib/data/README.md), e integraciones en [`lib/services/`](../../lib/services/README.md). [`test/`](../../test/README.md) sigue las áreas de código y conserva un solo punto de ejecución con `flutter test`.

Base de esta reorganización `26b9f34709cfb39068599e8f13db719b32387d5f`. Incluye vigencia, historial y rondas de necesidades del PR #210 y las correcciones de confirmación local y apertura de la base del PR #211.

## Buscar por función

Un guion indica que la fila carece de una pieza propia en esa columna. Las funciones que comparten reglas enlazan al mismo archivo.

| Funcionalidad | Pantallas | Dominio | Datos | Servicios | Pruebas |
| --- | --- | --- | --- | --- | --- |
| Compras y pagos | [`purchases`](../../lib/presentation/screens/purchases), [`suppliers`](../../lib/presentation/screens/suppliers) | [`models.dart`](../../lib/domain/models.dart), [`accounts`](../../lib/domain/accounts) | [`purchases`](../../lib/data/repositories/purchases), [`accounts`](../../lib/data/repositories/accounts), [`invoice_storage.dart`](../../lib/data/purchases/invoice_storage.dart) | — | [`purchases`](../../test/purchases), [`accounts`](../../test/accounts) |
| Inventario, lotes y PEPS | [`inventory`](../../lib/presentation/screens/inventory) | [`inventory_alerts.dart`](../../lib/domain/inventory/inventory_alerts.dart), [`read_models.dart`](../../lib/domain/read_models.dart) | [`stock_fifo_queries.dart`](../../lib/data/repositories/inventory/stock_fifo_queries.dart), [`inventory_repository.dart`](../../lib/data/repositories/inventory/inventory_repository.dart) | — | [`inventory`](../../test/inventory) |
| Aplicaciones | [`applications`](../../lib/presentation/screens/applications) | [`models.dart`](../../lib/domain/models.dart) | [`application_plan_repository.dart`](../../lib/data/repositories/applications/application_plan_repository.dart) | — | [`applications`](../../test/applications) |
| Planificación | [`planning`](../../lib/presentation/screens/planning) | [`models.dart`](../../lib/domain/models.dart) | [`applications`](../../lib/data/repositories/applications) | — | [`planning`](../../test/planning) |
| Campañas | [`campaigns`](../../lib/presentation/screens/campaigns), [`bindings`](../../lib/presentation/screens/union/bindings) | [`campaign_calendar.dart`](../../lib/domain/campaigns/campaign_calendar.dart), [`campaign_period_check.dart`](../../lib/domain/sync/bindings/campaign_period_check.dart) | [`campaigns`](../../lib/data/repositories/campaigns), [`central_binding_store.dart`](../../lib/data/sync/central_binding_store.dart) | [`sync_read.dart`](../../lib/services/sync/sync_read.dart) | [`campaigns`](../../test/campaigns), [`bindings`](../../test/union/bindings) |
| Personas y cuentas | [`people`](../../lib/presentation/screens/people), [`catalog_dialogs.dart`](../../lib/presentation/screens/catalogs/catalog_dialogs.dart) | [`person_roles.dart`](../../lib/domain/access/person_roles.dart), [`account_ledger.dart`](../../lib/domain/accounts/account_ledger.dart) | [`catalog_repository.dart`](../../lib/data/repositories/catalog_repository.dart), [`accounts`](../../lib/data/repositories/accounts) | — | [`accounts`](../../test/accounts), [`catalogs`](../../test/catalogs) |
| Necesidades declaradas | [`declared_needs_screen.dart`](../../lib/presentation/screens/union/needs/declared_needs_screen.dart) | [`declared_need_models.dart`](../../lib/domain/sync/needs/declared_need_models.dart) | [`declared_need_store.dart`](../../lib/data/sync/declared_need_store.dart) | [`sync_worker.dart`](../../lib/services/sync/sync_worker.dart) | [`needs`](../../test/union/needs) |
| Convocatorias | [`joint_purchases`](../../lib/presentation/screens/union/joint_purchases) | [`joint_purchases`](../../lib/domain/sync/joint_purchases) | [`joint_purchase_store.dart`](../../lib/data/sync/joint_purchase_store.dart) | [`joint_purchases`](../../lib/services/sync/joint_purchases) | [`joint_purchases`](../../test/union/joint_purchases) |
| Identificación de productos | [`central_binding_screen.dart`](../../lib/presentation/screens/union/bindings/central_binding_screen.dart), [`identification`](../../lib/presentation/screens/union/identification) | [`identification`](../../lib/domain/sync/identification) | [`identification_request_store.dart`](../../lib/data/sync/identification_request_store.dart), [`product_photo_storage.dart`](../../lib/data/catalogs/product_photo_storage.dart) | [`identification`](../../lib/services/sync/identification) | [`identification`](../../test/union/identification), [`bindings`](../../test/union/bindings) |
| Acceso y titular | [`access`](../../lib/presentation/screens/access) | [`access`](../../lib/domain/access) | [`access`](../../lib/data/access) | [`auth`](../../lib/services/auth), [`installation_access.dart`](../../lib/app/installation_access.dart) | [`access`](../../test/access) |
| Confirmación de operaciones | [`owner_reversal_flow.dart`](../../lib/presentation/screens/access/owner_reversal_flow.dart), [`late_operations_screen.dart`](../../lib/presentation/screens/operations/late_operations_screen.dart) | [`installation_access.dart`](../../lib/domain/access/installation_access.dart), [`repository_types.dart`](../../lib/domain/repository_types.dart) | [`farmer_operation_gate.dart`](../../lib/data/access/farmer_operation_gate.dart), [`operations`](../../lib/data/repositories/operations) | [`local_owner_credential.dart`](../../lib/services/auth/local_owner_credential.dart) | [`operations`](../../test/operations) |
| Respaldos | [`backups`](../../lib/presentation/screens/backups) | [`backups`](../../lib/domain/backups) | [`backup`](../../lib/data/backup) | [`backup`](../../lib/services/backup), [`guarded_restore.dart`](../../lib/app/guarded_restore.dart) | [`backups`](../../test/backups) |
| Voz | [`voice`](../../lib/presentation/voice), [`voice_capture_screen.dart`](../../lib/voice/ui/voice_capture_screen.dart) | [`voice_draft`](../../lib/voice_draft) | — | [`port`](../../lib/voice/port), [`session`](../../lib/voice/session), [`voice_evidence`](../../lib/voice_evidence) | [`voice`](../../test/voice), [`voice_draft`](../../test/voice_draft), [`voice_evidence`](../../test/voice_evidence) |
| Sincronización | [`union`](../../lib/presentation/screens/union) | [`sync`](../../lib/domain/sync) | [`sync`](../../lib/data/sync) | [`sync`](../../lib/services/sync), [`sync_lifecycle.dart`](../../lib/app/sync_lifecycle.dart) | [`sync`](../../test/union/sync) |
| Reportes | [`reports_screen.dart`](../../lib/presentation/screens/reports/reports_screen.dart) | [`reports`](../../lib/domain/reports) | [`typed_reads.dart`](../../lib/data/typed_reads.dart) | [`reports`](../../lib/services/reports) | [`reports`](../../test/reports) |
| Estimaciones y consumo | [`estimation`](../../lib/presentation/screens/union/estimation), [`consumption`](../../lib/presentation/screens/union/consumption) | [`estimation`](../../lib/domain/estimation), [`consumption`](../../lib/domain/sync/consumption) | [`estimation_copy_store.dart`](../../lib/data/estimation/estimation_copy_store.dart), [`consumption_publisher.dart`](../../lib/data/sync/consumption_publisher.dart) | [`estimation`](../../lib/services/estimation), [`sync_worker.dart`](../../lib/services/sync/sync_worker.dart) | [`estimation`](../../test/union/estimation), [`consumption`](../../test/union/consumption) |

## Archivos que abarcan más de un área

- [`models.dart`](../../lib/domain/models.dart), [`read_models.dart`](../../lib/domain/read_models.dart) y [`agro_gateway.dart`](../../lib/domain/agro_gateway.dart) conservan los contratos transversales. [`agro_repository.dart`](../../lib/data/agro_repository.dart) sigue siendo su entrada de persistencia.
- [`agro_providers.dart`](../../lib/presentation/providers/agro_providers.dart) reúne invalidaciones compartidas. [`catalog_dialogs.dart`](../../lib/presentation/screens/catalogs/catalog_dialogs.dart) reúne altas de varias entidades, incluidas las abiertas desde formularios de otras áreas.
- [`application_plan_repository.dart`](../../lib/data/repositories/applications/application_plan_repository.dart) mantiene juntas las escrituras de plan y aplicación. Las proyecciones que administra la cola siguen en [`data/sync`](../../lib/data/sync).
- La captura, interpretación y evidencia de voz mantienen sus límites en [`voice`](../../lib/voice), [`voice_draft`](../../lib/voice_draft) y [`voice_evidence`](../../lib/voice_evidence). Los arneses `test/support*` y las pruebas de dispositivo mantienen sus rutas.
- Los informes y evidencias históricas conservan las referencias de su momento. Usa la tabla siguiente para ubicar hoy un archivo citado antes de este cambio.

## Mapa completo de archivos movidos

Cada fila representa un archivo anterior y su ubicación actual. Los archivos ausentes de esta lista conservan su ruta.

### Composición

| Ruta anterior | Ruta nueva |
| --- | --- |
| `lib/app.dart` | [`lib/app/app.dart`](../../lib/app/app.dart) |
| `lib/guarded_restore.dart` | [`lib/app/guarded_restore.dart`](../../lib/app/guarded_restore.dart) |
| `lib/installation_access.dart` | [`lib/app/installation_access.dart`](../../lib/app/installation_access.dart) |
| `lib/local_data_providers.dart` | [`lib/app/local_data_providers.dart`](../../lib/app/local_data_providers.dart) |
| `lib/operation_mode_controller.dart` | [`lib/app/operation_mode_controller.dart`](../../lib/app/operation_mode_controller.dart) |

### Presentación

| Ruta anterior | Ruta nueva |
| --- | --- |
| `lib/presentation/screens/access_recovery_screen.dart` | [`lib/presentation/screens/access/access_recovery_screen.dart`](../../lib/presentation/screens/access/access_recovery_screen.dart) |
| `lib/presentation/screens/access_status_screen.dart` | [`lib/presentation/screens/access/access_status_screen.dart`](../../lib/presentation/screens/access/access_status_screen.dart) |
| `lib/presentation/screens/application_form/application_form_notifier.dart` | [`lib/presentation/screens/applications/form/application_form_notifier.dart`](../../lib/presentation/screens/applications/form/application_form_notifier.dart) |
| `lib/presentation/screens/application_form/application_form_state.dart` | [`lib/presentation/screens/applications/form/application_form_state.dart`](../../lib/presentation/screens/applications/form/application_form_state.dart) |
| `lib/presentation/screens/application_form/application_form_voice_adapter.dart` | [`lib/presentation/screens/applications/form/application_form_voice_adapter.dart`](../../lib/presentation/screens/applications/form/application_form_voice_adapter.dart) |
| `lib/presentation/screens/application_form/application_products_step.dart` | [`lib/presentation/screens/applications/form/application_products_step.dart`](../../lib/presentation/screens/applications/form/application_products_step.dart) |
| `lib/presentation/screens/application_form/application_review_step.dart` | [`lib/presentation/screens/applications/form/application_review_step.dart`](../../lib/presentation/screens/applications/form/application_review_step.dart) |
| `lib/presentation/screens/application_form/application_who_step.dart` | [`lib/presentation/screens/applications/form/application_who_step.dart`](../../lib/presentation/screens/applications/form/application_who_step.dart) |
| `lib/presentation/screens/application_form_screen.dart` | [`lib/presentation/screens/applications/application_form_screen.dart`](../../lib/presentation/screens/applications/application_form_screen.dart) |
| `lib/presentation/screens/applications_screen.dart` | [`lib/presentation/screens/applications/applications_screen.dart`](../../lib/presentation/screens/applications/applications_screen.dart) |
| `lib/presentation/screens/backup_recovery_key_screen.dart` | [`lib/presentation/screens/backups/backup_recovery_key_screen.dart`](../../lib/presentation/screens/backups/backup_recovery_key_screen.dart) |
| `lib/presentation/screens/campaigns_screen.dart` | [`lib/presentation/screens/campaigns/campaigns_screen.dart`](../../lib/presentation/screens/campaigns/campaigns_screen.dart) |
| `lib/presentation/screens/catalogs_screen.dart` | [`lib/presentation/screens/catalogs/catalogs_screen.dart`](../../lib/presentation/screens/catalogs/catalogs_screen.dart) |
| `lib/presentation/screens/central_binding_screen.dart` | [`lib/presentation/screens/union/bindings/central_binding_screen.dart`](../../lib/presentation/screens/union/bindings/central_binding_screen.dart) |
| `lib/presentation/screens/consumption_publish_screen.dart` | [`lib/presentation/screens/union/consumption/consumption_publish_screen.dart`](../../lib/presentation/screens/union/consumption/consumption_publish_screen.dart) |
| `lib/presentation/screens/dashboard_screen.dart` | [`lib/presentation/screens/home/dashboard_screen.dart`](../../lib/presentation/screens/home/dashboard_screen.dart) |
| `lib/presentation/screens/declared_needs_screen.dart` | [`lib/presentation/screens/union/needs/declared_needs_screen.dart`](../../lib/presentation/screens/union/needs/declared_needs_screen.dart) |
| `lib/presentation/screens/estimation_screen.dart` | [`lib/presentation/screens/union/estimation/estimation_screen.dart`](../../lib/presentation/screens/union/estimation/estimation_screen.dart) |
| `lib/presentation/screens/farm_logbook_screen.dart` | [`lib/presentation/screens/operations/farm_logbook_screen.dart`](../../lib/presentation/screens/operations/farm_logbook_screen.dart) |
| `lib/presentation/screens/first_activation_screen.dart` | [`lib/presentation/screens/access/first_activation_screen.dart`](../../lib/presentation/screens/access/first_activation_screen.dart) |
| `lib/presentation/screens/ind_b_suppliers_screen.dart` | [`lib/presentation/screens/suppliers/ind_b_suppliers_screen.dart`](../../lib/presentation/screens/suppliers/ind_b_suppliers_screen.dart) |
| `lib/presentation/screens/ind_c_chaco_costs_screen.dart` | [`lib/presentation/screens/farms/ind_c_chaco_costs_screen.dart`](../../lib/presentation/screens/farms/ind_c_chaco_costs_screen.dart) |
| `lib/presentation/screens/ind_c_chaco_detail_screen.dart` | [`lib/presentation/screens/farms/ind_c_chaco_detail_screen.dart`](../../lib/presentation/screens/farms/ind_c_chaco_detail_screen.dart) |
| `lib/presentation/screens/ind_chacos_screen.dart` | [`lib/presentation/screens/farms/ind_chacos_screen.dart`](../../lib/presentation/screens/farms/ind_chacos_screen.dart) |
| `lib/presentation/screens/ind_home.dart` | [`lib/presentation/screens/home/ind_home.dart`](../../lib/presentation/screens/home/ind_home.dart) |
| `lib/presentation/screens/inventory_alerts_screen.dart` | [`lib/presentation/screens/inventory/inventory_alerts_screen.dart`](../../lib/presentation/screens/inventory/inventory_alerts_screen.dart) |
| `lib/presentation/screens/inventory_detail_screen.dart` | [`lib/presentation/screens/inventory/inventory_detail_screen.dart`](../../lib/presentation/screens/inventory/inventory_detail_screen.dart) |
| `lib/presentation/screens/inventory_screen.dart` | [`lib/presentation/screens/inventory/inventory_screen.dart`](../../lib/presentation/screens/inventory/inventory_screen.dart) |
| `lib/presentation/screens/joint_purchase_detail_screen.dart` | [`lib/presentation/screens/union/joint_purchases/joint_purchase_detail_screen.dart`](../../lib/presentation/screens/union/joint_purchases/joint_purchase_detail_screen.dart) |
| `lib/presentation/screens/joint_purchases_screen.dart` | [`lib/presentation/screens/union/joint_purchases/joint_purchases_screen.dart`](../../lib/presentation/screens/union/joint_purchases/joint_purchases_screen.dart) |
| `lib/presentation/screens/late_operations_screen.dart` | [`lib/presentation/screens/operations/late_operations_screen.dart`](../../lib/presentation/screens/operations/late_operations_screen.dart) |
| `lib/presentation/screens/more_screen.dart` | [`lib/presentation/screens/settings/more_screen.dart`](../../lib/presentation/screens/settings/more_screen.dart) |
| `lib/presentation/screens/operation_mode_screen.dart` | [`lib/presentation/screens/settings/operation_mode_screen.dart`](../../lib/presentation/screens/settings/operation_mode_screen.dart) |
| `lib/presentation/screens/operations_screen.dart` | [`lib/presentation/screens/operations/operations_screen.dart`](../../lib/presentation/screens/operations/operations_screen.dart) |
| `lib/presentation/screens/owner_credential_screen.dart` | [`lib/presentation/screens/access/owner_credential_screen.dart`](../../lib/presentation/screens/access/owner_credential_screen.dart) |
| `lib/presentation/screens/owner_setup_screen.dart` | [`lib/presentation/screens/access/owner_setup_screen.dart`](../../lib/presentation/screens/access/owner_setup_screen.dart) |
| `lib/presentation/screens/person_detail_screen.dart` | [`lib/presentation/screens/people/person_detail_screen.dart`](../../lib/presentation/screens/people/person_detail_screen.dart) |
| `lib/presentation/screens/persons_screen.dart` | [`lib/presentation/screens/people/persons_screen.dart`](../../lib/presentation/screens/people/persons_screen.dart) |
| `lib/presentation/screens/plan_form_screen.dart` | [`lib/presentation/screens/planning/plan_form_screen.dart`](../../lib/presentation/screens/planning/plan_form_screen.dart) |
| `lib/presentation/screens/plan_form_voice.dart` | [`lib/presentation/screens/planning/plan_form_voice.dart`](../../lib/presentation/screens/planning/plan_form_voice.dart) |
| `lib/presentation/screens/planning_screen.dart` | [`lib/presentation/screens/planning/planning_screen.dart`](../../lib/presentation/screens/planning/planning_screen.dart) |
| `lib/presentation/screens/purchase_detail_screen.dart` | [`lib/presentation/screens/purchases/purchase_detail_screen.dart`](../../lib/presentation/screens/purchases/purchase_detail_screen.dart) |
| `lib/presentation/screens/purchase_form/purchase_form_notifier.dart` | [`lib/presentation/screens/purchases/form/purchase_form_notifier.dart`](../../lib/presentation/screens/purchases/form/purchase_form_notifier.dart) |
| `lib/presentation/screens/purchase_form/purchase_form_state.dart` | [`lib/presentation/screens/purchases/form/purchase_form_state.dart`](../../lib/presentation/screens/purchases/form/purchase_form_state.dart) |
| `lib/presentation/screens/purchase_form/purchase_form_voice_adapter.dart` | [`lib/presentation/screens/purchases/form/purchase_form_voice_adapter.dart`](../../lib/presentation/screens/purchases/form/purchase_form_voice_adapter.dart) |
| `lib/presentation/screens/purchase_form/purchase_items_step.dart` | [`lib/presentation/screens/purchases/form/purchase_items_step.dart`](../../lib/presentation/screens/purchases/form/purchase_items_step.dart) |
| `lib/presentation/screens/purchase_form/purchase_line_sheet.dart` | [`lib/presentation/screens/purchases/form/purchase_line_sheet.dart`](../../lib/presentation/screens/purchases/form/purchase_line_sheet.dart) |
| `lib/presentation/screens/purchase_form/purchase_review_step.dart` | [`lib/presentation/screens/purchases/form/purchase_review_step.dart`](../../lib/presentation/screens/purchases/form/purchase_review_step.dart) |
| `lib/presentation/screens/purchase_form_screen.dart` | [`lib/presentation/screens/purchases/purchase_form_screen.dart`](../../lib/presentation/screens/purchases/purchase_form_screen.dart) |
| `lib/presentation/screens/purchases_screen.dart` | [`lib/presentation/screens/purchases/purchases_screen.dart`](../../lib/presentation/screens/purchases/purchases_screen.dart) |
| `lib/presentation/screens/reauthentication_screen.dart` | [`lib/presentation/screens/access/reauthentication_screen.dart`](../../lib/presentation/screens/access/reauthentication_screen.dart) |
| `lib/presentation/screens/remote_backup_screen.dart` | [`lib/presentation/screens/backups/remote_backup_screen.dart`](../../lib/presentation/screens/backups/remote_backup_screen.dart) |
| `lib/presentation/screens/reports_screen.dart` | [`lib/presentation/screens/reports/reports_screen.dart`](../../lib/presentation/screens/reports/reports_screen.dart) |
| `lib/presentation/screens/settlements_screen.dart` | [`lib/presentation/screens/people/settlements_screen.dart`](../../lib/presentation/screens/people/settlements_screen.dart) |
| `lib/presentation/screens/sync_status_screen.dart` | [`lib/presentation/screens/union/sync_status_screen.dart`](../../lib/presentation/screens/union/sync_status_screen.dart) |
| `lib/presentation/screens/transfer_form_screen.dart` | [`lib/presentation/screens/transfers/transfer_form_screen.dart`](../../lib/presentation/screens/transfers/transfer_form_screen.dart) |
| `lib/presentation/screens/transfers_screen.dart` | [`lib/presentation/screens/transfers/transfers_screen.dart`](../../lib/presentation/screens/transfers/transfers_screen.dart) |
| `lib/presentation/screens/union_screen.dart` | [`lib/presentation/screens/union/union_screen.dart`](../../lib/presentation/screens/union/union_screen.dart) |
| `lib/presentation/widgets/account_statement_view.dart` | [`lib/presentation/screens/people/account_statement_view.dart`](../../lib/presentation/screens/people/account_statement_view.dart) |
| `lib/presentation/widgets/adaptive_entity_picker.dart` | [`lib/presentation/widgets/forms/adaptive_entity_picker.dart`](../../lib/presentation/widgets/forms/adaptive_entity_picker.dart) |
| `lib/presentation/widgets/application_expiry_notice.dart` | [`lib/presentation/screens/applications/application_expiry_notice.dart`](../../lib/presentation/screens/applications/application_expiry_notice.dart) |
| `lib/presentation/widgets/campaign_actions.dart` | [`lib/presentation/screens/campaigns/campaign_actions.dart`](../../lib/presentation/screens/campaigns/campaign_actions.dart) |
| `lib/presentation/widgets/campaign_period_editor.dart` | [`lib/presentation/screens/campaigns/campaign_period_editor.dart`](../../lib/presentation/screens/campaigns/campaign_period_editor.dart) |
| `lib/presentation/widgets/catalog_dialogs.dart` | [`lib/presentation/screens/catalogs/catalog_dialogs.dart`](../../lib/presentation/screens/catalogs/catalog_dialogs.dart) |
| `lib/presentation/widgets/common.dart` | [`lib/presentation/widgets/layout/common.dart`](../../lib/presentation/widgets/layout/common.dart) |
| `lib/presentation/widgets/identification_clarification_sheet.dart` | [`lib/presentation/screens/union/identification/identification_clarification_sheet.dart`](../../lib/presentation/screens/union/identification/identification_clarification_sheet.dart) |
| `lib/presentation/widgets/identification_texts.dart` | [`lib/presentation/screens/union/identification/identification_texts.dart`](../../lib/presentation/screens/union/identification/identification_texts.dart) |
| `lib/presentation/widgets/ind_c_chacos_ui.dart` | [`lib/presentation/screens/farms/ind_c_chacos_ui.dart`](../../lib/presentation/screens/farms/ind_c_chacos_ui.dart) |
| `lib/presentation/widgets/ind_connection_sheet.dart` | [`lib/presentation/screens/union/ind_connection_sheet.dart`](../../lib/presentation/screens/union/ind_connection_sheet.dart) |
| `lib/presentation/widgets/joint_purchase_access_review.dart` | [`lib/presentation/screens/union/joint_purchases/joint_purchase_access_review.dart`](../../lib/presentation/screens/union/joint_purchases/joint_purchase_access_review.dart) |
| `lib/presentation/widgets/joint_purchase_texts.dart` | [`lib/presentation/screens/union/joint_purchases/joint_purchase_texts.dart`](../../lib/presentation/screens/union/joint_purchases/joint_purchase_texts.dart) |
| `lib/presentation/widgets/label_photo_sheet.dart` | [`lib/presentation/screens/union/identification/label_photo_sheet.dart`](../../lib/presentation/screens/union/identification/label_photo_sheet.dart) |
| `lib/presentation/widgets/local_backup_actions.dart` | [`lib/presentation/screens/backups/local_backup_actions.dart`](../../lib/presentation/screens/backups/local_backup_actions.dart) |
| `lib/presentation/widgets/mode_notice.dart` | [`lib/presentation/widgets/forms/mode_notice.dart`](../../lib/presentation/widgets/forms/mode_notice.dart) |
| `lib/presentation/widgets/owner_reversal_flow.dart` | [`lib/presentation/screens/access/owner_reversal_flow.dart`](../../lib/presentation/screens/access/owner_reversal_flow.dart) |
| `lib/presentation/widgets/provider_payment_fields.dart` | [`lib/presentation/screens/purchases/provider_payment_fields.dart`](../../lib/presentation/screens/purchases/provider_payment_fields.dart) |
| `lib/presentation/widgets/rdm2_b_lotes.dart` | [`lib/presentation/screens/inventory/rdm2_b_lotes.dart`](../../lib/presentation/screens/inventory/rdm2_b_lotes.dart) |
| `lib/presentation/widgets/rdm2_c_account_detail.dart` | [`lib/presentation/screens/people/rdm2_c_account_detail.dart`](../../lib/presentation/screens/people/rdm2_c_account_detail.dart) |
| `lib/presentation/widgets/rdm2_c_accounts.dart` | [`lib/presentation/screens/people/rdm2_c_accounts.dart`](../../lib/presentation/screens/people/rdm2_c_accounts.dart) |
| `lib/presentation/widgets/rdm2_c_person_search.dart` | [`lib/presentation/screens/people/rdm2_c_person_search.dart`](../../lib/presentation/screens/people/rdm2_c_person_search.dart) |
| `lib/presentation/widgets/rdm_a_list.dart` | [`lib/presentation/widgets/layout/rdm_a_list.dart`](../../lib/presentation/widgets/layout/rdm_a_list.dart) |
| `lib/presentation/widgets/rdm_a_payment.dart` | [`lib/presentation/screens/people/rdm_a_payment.dart`](../../lib/presentation/screens/people/rdm_a_payment.dart) |
| `lib/presentation/widgets/rdm_a_people.dart` | [`lib/presentation/widgets/layout/rdm_a_people.dart`](../../lib/presentation/widgets/layout/rdm_a_people.dart) |
| `lib/presentation/widgets/rdm_b_purchase_actions.dart` | [`lib/presentation/screens/purchases/rdm_b_purchase_actions.dart`](../../lib/presentation/screens/purchases/rdm_b_purchase_actions.dart) |
| `lib/presentation/widgets/rdm_b_ui.dart` | [`lib/presentation/widgets/layout/rdm_b_ui.dart`](../../lib/presentation/widgets/layout/rdm_b_ui.dart) |
| `lib/presentation/widgets/rdm_c_identification.dart` | [`lib/presentation/screens/union/identification/rdm_c_identification.dart`](../../lib/presentation/screens/union/identification/rdm_c_identification.dart) |
| `lib/presentation/widgets/rdm_c_joint.dart` | [`lib/presentation/screens/union/joint_purchases/rdm_c_joint.dart`](../../lib/presentation/screens/union/joint_purchases/rdm_c_joint.dart) |
| `lib/presentation/widgets/rdm_c_page.dart` | [`lib/presentation/widgets/layout/rdm_c_page.dart`](../../lib/presentation/widgets/layout/rdm_c_page.dart) |
| `lib/presentation/widgets/register_sheet.dart` | [`lib/presentation/widgets/forms/register_sheet.dart`](../../lib/presentation/widgets/forms/register_sheet.dart) |
| `lib/presentation/widgets/sync_lifecycle.dart` | [`lib/app/sync_lifecycle.dart`](../../lib/app/sync_lifecycle.dart) |
| `lib/presentation/widgets/sync_status_banner.dart` | [`lib/presentation/screens/union/sync_status_banner.dart`](../../lib/presentation/screens/union/sync_status_banner.dart) |
| `lib/presentation/widgets/union_updates.dart` | [`lib/presentation/screens/union/union_updates.dart`](../../lib/presentation/screens/union/union_updates.dart) |

### Dominio

| Ruta anterior | Ruta nueva |
| --- | --- |
| `lib/domain/account_ledger.dart` | [`lib/domain/accounts/account_ledger.dart`](../../lib/domain/accounts/account_ledger.dart) |
| `lib/domain/account_texts.dart` | [`lib/domain/accounts/account_texts.dart`](../../lib/domain/accounts/account_texts.dart) |
| `lib/domain/backup_models.dart` | [`lib/domain/backups/backup_models.dart`](../../lib/domain/backups/backup_models.dart) |
| `lib/domain/campaign_calendar.dart` | [`lib/domain/campaigns/campaign_calendar.dart`](../../lib/domain/campaigns/campaign_calendar.dart) |
| `lib/domain/ind_c_chacos_models.dart` | [`lib/domain/farms/ind_c_chacos_models.dart`](../../lib/domain/farms/ind_c_chacos_models.dart) |
| `lib/domain/installation_access.dart` | [`lib/domain/access/installation_access.dart`](../../lib/domain/access/installation_access.dart) |
| `lib/domain/installation_identity.dart` | [`lib/domain/access/installation_identity.dart`](../../lib/domain/access/installation_identity.dart) |
| `lib/domain/inventory_alerts.dart` | [`lib/domain/inventory/inventory_alerts.dart`](../../lib/domain/inventory/inventory_alerts.dart) |
| `lib/domain/operation_mode.dart` | [`lib/domain/access/operation_mode.dart`](../../lib/domain/access/operation_mode.dart) |
| `lib/domain/owner_binding_models.dart` | [`lib/domain/access/owner_binding_models.dart`](../../lib/domain/access/owner_binding_models.dart) |
| `lib/domain/person_roles.dart` | [`lib/domain/access/person_roles.dart`](../../lib/domain/access/person_roles.dart) |
| `lib/domain/product_photo.dart` | [`lib/domain/catalogs/product_photo.dart`](../../lib/domain/catalogs/product_photo.dart) |
| `lib/domain/restore_ownership.dart` | [`lib/domain/backups/restore_ownership.dart`](../../lib/domain/backups/restore_ownership.dart) |
| `lib/domain/restore_safety_models.dart` | [`lib/domain/backups/restore_safety_models.dart`](../../lib/domain/backups/restore_safety_models.dart) |
| `lib/domain/sync/campaign_period_check.dart` | [`lib/domain/sync/bindings/campaign_period_check.dart`](../../lib/domain/sync/bindings/campaign_period_check.dart) |
| `lib/domain/sync/central_binding_models.dart` | [`lib/domain/sync/bindings/central_binding_models.dart`](../../lib/domain/sync/bindings/central_binding_models.dart) |
| `lib/domain/sync/central_references.dart` | [`lib/domain/sync/bindings/central_references.dart`](../../lib/domain/sync/bindings/central_references.dart) |
| `lib/domain/sync/consumption_projection.dart` | [`lib/domain/sync/consumption/consumption_projection.dart`](../../lib/domain/sync/consumption/consumption_projection.dart) |
| `lib/domain/sync/consumption_publisher_models.dart` | [`lib/domain/sync/consumption/consumption_publisher_models.dart`](../../lib/domain/sync/consumption/consumption_publisher_models.dart) |
| `lib/domain/sync/declared_need_models.dart` | [`lib/domain/sync/needs/declared_need_models.dart`](../../lib/domain/sync/needs/declared_need_models.dart) |
| `lib/domain/sync/identification_models.dart` | [`lib/domain/sync/identification/identification_models.dart`](../../lib/domain/sync/identification/identification_models.dart) |
| `lib/domain/sync/identification_view.dart` | [`lib/domain/sync/identification/identification_view.dart`](../../lib/domain/sync/identification/identification_view.dart) |
| `lib/domain/sync/joint_purchase_call_view.dart` | [`lib/domain/sync/joint_purchases/joint_purchase_call_view.dart`](../../lib/domain/sync/joint_purchases/joint_purchase_call_view.dart) |
| `lib/domain/sync/joint_purchase_models.dart` | [`lib/domain/sync/joint_purchases/joint_purchase_models.dart`](../../lib/domain/sync/joint_purchases/joint_purchase_models.dart) |

### Datos

| Ruta anterior | Ruta nueva |
| --- | --- |
| `lib/data/account_ledger_query.dart` | [`lib/data/repositories/accounts/account_ledger_query.dart`](../../lib/data/repositories/accounts/account_ledger_query.dart) |
| `lib/data/app_database.dart` | [`lib/data/database/app_database.dart`](../../lib/data/database/app_database.dart) |
| `lib/data/backup_container_reader.dart` | [`lib/data/backup/backup_container_reader.dart`](../../lib/data/backup/backup_container_reader.dart) |
| `lib/data/backup_encryption.dart` | [`lib/data/backup/backup_encryption.dart`](../../lib/data/backup/backup_encryption.dart) |
| `lib/data/backup_service.dart` | [`lib/data/backup/backup_service.dart`](../../lib/data/backup/backup_service.dart) |
| `lib/data/database_replacement.dart` | [`lib/data/database/database_replacement.dart`](../../lib/data/database/database_replacement.dart) |
| `lib/data/estimation_copy_store.dart` | [`lib/data/estimation/estimation_copy_store.dart`](../../lib/data/estimation/estimation_copy_store.dart) |
| `lib/data/farmer_operation_gate.dart` | [`lib/data/access/farmer_operation_gate.dart`](../../lib/data/access/farmer_operation_gate.dart) |
| `lib/data/ind_c_chacos_reads.dart` | [`lib/data/farms/ind_c_chacos_reads.dart`](../../lib/data/farms/ind_c_chacos_reads.dart) |
| `lib/data/installation_client_id_store.dart` | [`lib/data/access/installation_client_id_store.dart`](../../lib/data/access/installation_client_id_store.dart) |
| `lib/data/installation_identity_initializer.dart` | [`lib/data/access/installation_identity_initializer.dart`](../../lib/data/access/installation_identity_initializer.dart) |
| `lib/data/invoice_storage.dart` | [`lib/data/purchases/invoice_storage.dart`](../../lib/data/purchases/invoice_storage.dart) |
| `lib/data/late_operation_codec.dart` | [`lib/data/repositories/operations/late_operation_codec.dart`](../../lib/data/repositories/operations/late_operation_codec.dart) |
| `lib/data/operation_mode_store.dart` | [`lib/data/access/operation_mode_store.dart`](../../lib/data/access/operation_mode_store.dart) |
| `lib/data/owner_binding_store.dart` | [`lib/data/access/owner_binding_store.dart`](../../lib/data/access/owner_binding_store.dart) |
| `lib/data/product_photo_storage.dart` | [`lib/data/catalogs/product_photo_storage.dart`](../../lib/data/catalogs/product_photo_storage.dart) |
| `lib/data/repositories/account_queries.dart` | [`lib/data/repositories/accounts/account_queries.dart`](../../lib/data/repositories/accounts/account_queries.dart) |
| `lib/data/repositories/account_repository.dart` | [`lib/data/repositories/accounts/account_repository.dart`](../../lib/data/repositories/accounts/account_repository.dart) |
| `lib/data/repositories/application_plan_queries.dart` | [`lib/data/repositories/applications/application_plan_queries.dart`](../../lib/data/repositories/applications/application_plan_queries.dart) |
| `lib/data/repositories/application_plan_repository.dart` | [`lib/data/repositories/applications/application_plan_repository.dart`](../../lib/data/repositories/applications/application_plan_repository.dart) |
| `lib/data/repositories/campaign_period_queries.dart` | [`lib/data/repositories/campaigns/campaign_period_queries.dart`](../../lib/data/repositories/campaigns/campaign_period_queries.dart) |
| `lib/data/repositories/campaign_repository.dart` | [`lib/data/repositories/campaigns/campaign_repository.dart`](../../lib/data/repositories/campaigns/campaign_repository.dart) |
| `lib/data/repositories/inventory_queries.dart` | [`lib/data/repositories/inventory/inventory_queries.dart`](../../lib/data/repositories/inventory/inventory_queries.dart) |
| `lib/data/repositories/inventory_repository.dart` | [`lib/data/repositories/inventory/inventory_repository.dart`](../../lib/data/repositories/inventory/inventory_repository.dart) |
| `lib/data/repositories/late_operation_repository.dart` | [`lib/data/repositories/operations/late_operation_repository.dart`](../../lib/data/repositories/operations/late_operation_repository.dart) |
| `lib/data/repositories/purchase_repository.dart` | [`lib/data/repositories/purchases/purchase_repository.dart`](../../lib/data/repositories/purchases/purchase_repository.dart) |
| `lib/data/repositories/reversal_operations.dart` | [`lib/data/repositories/operations/reversal_operations.dart`](../../lib/data/repositories/operations/reversal_operations.dart) |
| `lib/data/repositories/reversal_repository.dart` | [`lib/data/repositories/operations/reversal_repository.dart`](../../lib/data/repositories/operations/reversal_repository.dart) |
| `lib/data/repositories/stock_fifo_queries.dart` | [`lib/data/repositories/inventory/stock_fifo_queries.dart`](../../lib/data/repositories/inventory/stock_fifo_queries.dart) |
| `lib/data/repositories/transfer_repository.dart` | [`lib/data/repositories/transfers/transfer_repository.dart`](../../lib/data/repositories/transfers/transfer_repository.dart) |
| `lib/data/restore_safety_copies.dart` | [`lib/data/backup/restore_safety_copies.dart`](../../lib/data/backup/restore_safety_copies.dart) |

### Servicios

| Ruta anterior | Ruta nueva |
| --- | --- |
| `lib/services/sync/identification_api.dart` | [`lib/services/sync/identification/identification_api.dart`](../../lib/services/sync/identification/identification_api.dart) |
| `lib/services/sync/identification_request_sender.dart` | [`lib/services/sync/identification/identification_request_sender.dart`](../../lib/services/sync/identification/identification_request_sender.dart) |
| `lib/services/sync/joint_purchase_api.dart` | [`lib/services/sync/joint_purchases/joint_purchase_api.dart`](../../lib/services/sync/joint_purchases/joint_purchase_api.dart) |
| `lib/services/sync/joint_purchase_sender.dart` | [`lib/services/sync/joint_purchases/joint_purchase_sender.dart`](../../lib/services/sync/joint_purchases/joint_purchase_sender.dart) |

### Pruebas

| Ruta anterior | Ruta nueva |
| --- | --- |
| `test/adaptive_picker_test.dart` | [`test/presentation/adaptive_picker_test.dart`](../../test/presentation/adaptive_picker_test.dart) |
| `test/app_log_test.dart` | [`test/app/app_log_test.dart`](../../test/app/app_log_test.dart) |
| `test/auth_v2_api_test.dart` | [`test/access/auth_v2_api_test.dart`](../../test/access/auth_v2_api_test.dart) |
| `test/back_navigation_test.dart` | [`test/app/back_navigation_test.dart`](../../test/app/back_navigation_test.dart) |
| `test/backup_android_semantics_test.dart` | [`test/backups/backup_android_semantics_test.dart`](../../test/backups/backup_android_semantics_test.dart) |
| `test/backup_container_support.dart` | [`test/backups/backup_container_support.dart`](../../test/backups/backup_container_support.dart) |
| `test/backup_container_test.dart` | [`test/backups/backup_container_test.dart`](../../test/backups/backup_container_test.dart) |
| `test/backup_export_atomic_test.dart` | [`test/backups/backup_export_atomic_test.dart`](../../test/backups/backup_export_atomic_test.dart) |
| `test/backup_restore_sha256_test.dart` | [`test/backups/backup_restore_sha256_test.dart`](../../test/backups/backup_restore_sha256_test.dart) |
| `test/backup_service_test.dart` | [`test/backups/backup_service_test.dart`](../../test/backups/backup_service_test.dart) |
| `test/campaign_lifecycle_test.dart` | [`test/campaigns/campaign_lifecycle_test.dart`](../../test/campaigns/campaign_lifecycle_test.dart) |
| `test/campaign_lifecycle_ui_test.dart` | [`test/campaigns/campaign_lifecycle_ui_test.dart`](../../test/campaigns/campaign_lifecycle_ui_test.dart) |
| `test/catalog_persons_test.dart` | [`test/catalogs/catalog_persons_test.dart`](../../test/catalogs/catalog_persons_test.dart) |
| `test/catalogs_archive_confirm_test.dart` | [`test/catalogs/catalogs_archive_confirm_test.dart`](../../test/catalogs/catalogs_archive_confirm_test.dart) |
| `test/central_reference_binding_test.dart` | [`test/union/bindings/central_reference_binding_test.dart`](../../test/union/bindings/central_reference_binding_test.dart) |
| `test/cierre_c_costo_por_chaco_export_test.dart` | [`test/reports/cierre_c_costo_por_chaco_export_test.dart`](../../test/reports/cierre_c_costo_por_chaco_export_test.dart) |
| `test/cierre_e_decision_sesion_caducada_test.dart` | [`test/access/cierre_e_decision_sesion_caducada_test.dart`](../../test/access/cierre_e_decision_sesion_caducada_test.dart) |
| `test/collective_consumption_sync_test.dart` | [`test/union/consumption/collective_consumption_sync_test.dart`](../../test/union/consumption/collective_consumption_sync_test.dart) |
| `test/consumption_confirmation_test.dart` | [`test/union/consumption/consumption_confirmation_test.dart`](../../test/union/consumption/consumption_confirmation_test.dart) |
| `test/consumption_projection_test.dart` | [`test/union/consumption/consumption_projection_test.dart`](../../test/union/consumption/consumption_projection_test.dart) |
| `test/consumption_publish_screen_test.dart` | [`test/union/consumption/consumption_publish_screen_test.dart`](../../test/union/consumption/consumption_publish_screen_test.dart) |
| `test/d04_imputacion_base_test.dart` | [`test/accounts/d04_imputacion_base_test.dart`](../../test/accounts/d04_imputacion_base_test.dart) |
| `test/d04_imputacion_ledger_test.dart` | [`test/accounts/d04_imputacion_ledger_test.dart`](../../test/accounts/d04_imputacion_ledger_test.dart) |
| `test/d04_imputacion_real_ops_test.dart` | [`test/accounts/d04_imputacion_real_ops_test.dart`](../../test/accounts/d04_imputacion_real_ops_test.dart) |
| `test/date_display_test.dart` | [`test/campaigns/date_display_test.dart`](../../test/campaigns/date_display_test.dart) |
| `test/declared_need_round_history_test.dart` | [`test/union/needs/declared_need_round_history_test.dart`](../../test/union/needs/declared_need_round_history_test.dart) |
| `test/declared_need_test.dart` | [`test/union/needs/declared_need_test.dart`](../../test/union/needs/declared_need_test.dart) |
| `test/destructive_actions_test.dart` | [`test/operations/destructive_actions_test.dart`](../../test/operations/destructive_actions_test.dart) |
| `test/e12_pending_operation_return_test.dart` | [`test/operations/e12_pending_operation_return_test.dart`](../../test/operations/e12_pending_operation_return_test.dart) |
| `test/e12_pin_offer_screen_test.dart` | [`test/operations/e12_pin_offer_screen_test.dart`](../../test/operations/e12_pin_offer_screen_test.dart) |
| `test/e15_consumo_propio_base_test.dart` | [`test/accounts/e15_consumo_propio_base_test.dart`](../../test/accounts/e15_consumo_propio_base_test.dart) |
| `test/e15_consumo_propio_ledger_test.dart` | [`test/accounts/e15_consumo_propio_ledger_test.dart`](../../test/accounts/e15_consumo_propio_ledger_test.dart) |
| `test/e1_binding_after_identification_test.dart` | [`test/union/bindings/e1_binding_after_identification_test.dart`](../../test/union/bindings/e1_binding_after_identification_test.dart) |
| `test/e1_binding_screen_identification_test.dart` | [`test/union/bindings/e1_binding_screen_identification_test.dart`](../../test/union/bindings/e1_binding_screen_identification_test.dart) |
| `test/e1_catalog_label_photo_test.dart` | [`test/catalogs/e1_catalog_label_photo_test.dart`](../../test/catalogs/e1_catalog_label_photo_test.dart) |
| `test/e1_identification_sender_test.dart` | [`test/union/identification/e1_identification_sender_test.dart`](../../test/union/identification/e1_identification_sender_test.dart) |
| `test/e1_identification_store_test.dart` | [`test/union/identification/e1_identification_store_test.dart`](../../test/union/identification/e1_identification_store_test.dart) |
| `test/e1_product_photo_test.dart` | [`test/catalogs/e1_product_photo_test.dart`](../../test/catalogs/e1_product_photo_test.dart) |
| `test/e2_joint_purchase_isolation_test.dart` | [`test/union/joint_purchases/e2_joint_purchase_isolation_test.dart`](../../test/union/joint_purchases/e2_joint_purchase_isolation_test.dart) |
| `test/e2_joint_purchase_screens_test.dart` | [`test/union/joint_purchases/e2_joint_purchase_screens_test.dart`](../../test/union/joint_purchases/e2_joint_purchase_screens_test.dart) |
| `test/e2_joint_purchase_sender_test.dart` | [`test/union/joint_purchases/e2_joint_purchase_sender_test.dart`](../../test/union/joint_purchases/e2_joint_purchase_sender_test.dart) |
| `test/e2_joint_purchase_store_test.dart` | [`test/union/joint_purchases/e2_joint_purchase_store_test.dart`](../../test/union/joint_purchases/e2_joint_purchase_store_test.dart) |
| `test/e2_pa_responsible_test.dart` | [`test/applications/e2_pa_responsible_test.dart`](../../test/applications/e2_pa_responsible_test.dart) |
| `test/e2e_scenario_test.dart` | [`test/app/e2e_scenario_test.dart`](../../test/app/e2e_scenario_test.dart) |
| `test/e2e_v5_test.dart` | [`test/app/e2e_v5_test.dart`](../../test/app/e2e_v5_test.dart) |
| `test/error_states_test.dart` | [`test/presentation/error_states_test.dart`](../../test/presentation/error_states_test.dart) |
| `test/existing_session_screen_test.dart` | [`test/access/existing_session_screen_test.dart`](../../test/access/existing_session_screen_test.dart) |
| `test/existing_session_startup_test.dart` | [`test/access/existing_session_startup_test.dart`](../../test/access/existing_session_startup_test.dart) |
| `test/f03_access_recovery_app_test.dart` | [`test/access/f03_access_recovery_app_test.dart`](../../test/access/f03_access_recovery_app_test.dart) |
| `test/f03_access_recovery_test.dart` | [`test/access/f03_access_recovery_test.dart`](../../test/access/f03_access_recovery_test.dart) |
| `test/f03_local_owner_credential_test.dart` | [`test/access/f03_local_owner_credential_test.dart`](../../test/access/f03_local_owner_credential_test.dart) |
| `test/f03_owner_online_confirmation_test.dart` | [`test/access/f03_owner_online_confirmation_test.dart`](../../test/access/f03_owner_online_confirmation_test.dart) |
| `test/f04_activation_app_policy_test.dart` | [`test/access/f04_activation_app_policy_test.dart`](../../test/access/f04_activation_app_policy_test.dart) |
| `test/f04_activation_not_yet_test.dart` | [`test/access/f04_activation_not_yet_test.dart`](../../test/access/f04_activation_not_yet_test.dart) |
| `test/f04_admin_owner_restore_ui_test.dart` | [`test/access/f04_admin_owner_restore_ui_test.dart`](../../test/access/f04_admin_owner_restore_ui_test.dart) |
| `test/f04_av_inventory_alerts_test.dart` | [`test/inventory/f04_av_inventory_alerts_test.dart`](../../test/inventory/f04_av_inventory_alerts_test.dart) |
| `test/f04_av_inventory_alerts_ui_test.dart` | [`test/inventory/f04_av_inventory_alerts_ui_test.dart`](../../test/inventory/f04_av_inventory_alerts_ui_test.dart) |
| `test/f04_bug_01_reverse_transfer_test.dart` | [`test/transfers/f04_bug_01_reverse_transfer_test.dart`](../../test/transfers/f04_bug_01_reverse_transfer_test.dart) |
| `test/f04_bug_02_reverse_purchase_after_transfer_test.dart` | [`test/transfers/f04_bug_02_reverse_purchase_after_transfer_test.dart`](../../test/transfers/f04_bug_02_reverse_purchase_after_transfer_test.dart) |
| `test/f04_c2_binding_screen_test.dart` | [`test/union/bindings/f04_c2_binding_screen_test.dart`](../../test/union/bindings/f04_c2_binding_screen_test.dart) |
| `test/f04_c2_campaign_period_test.dart` | [`test/union/bindings/f04_c2_campaign_period_test.dart`](../../test/union/bindings/f04_c2_campaign_period_test.dart) |
| `test/f04_c2_period_regression_test.dart` | [`test/union/bindings/f04_c2_period_regression_test.dart`](../../test/union/bindings/f04_c2_period_regression_test.dart) |
| `test/f04_c2_queue_reconciliation_test.dart` | [`test/union/bindings/f04_c2_queue_reconciliation_test.dart`](../../test/union/bindings/f04_c2_queue_reconciliation_test.dart) |
| `test/f04_campaign_dialogs_ui_test.dart` | [`test/campaigns/f04_campaign_dialogs_ui_test.dart`](../../test/campaigns/f04_campaign_dialogs_ui_test.dart) |
| `test/f04_campaign_effective_date_test.dart` | [`test/campaigns/f04_campaign_effective_date_test.dart`](../../test/campaigns/f04_campaign_effective_date_test.dart) |
| `test/f04_effective_date_form_test.dart` | [`test/campaigns/f04_effective_date_form_test.dart`](../../test/campaigns/f04_effective_date_form_test.dart) |
| `test/f04_historical_admin_owner_test.dart` | [`test/access/f04_historical_admin_owner_test.dart`](../../test/access/f04_historical_admin_owner_test.dart) |
| `test/f04_install_policy_migration_test.dart` | [`test/access/f04_install_policy_migration_test.dart`](../../test/access/f04_install_policy_migration_test.dart) |
| `test/f04_installation_access_test.dart` | [`test/access/f04_installation_access_test.dart`](../../test/access/f04_installation_access_test.dart) |
| `test/f04_mode_race_test.dart` | [`test/access/f04_mode_race_test.dart`](../../test/access/f04_mode_race_test.dart) |
| `test/f04_operation_mode_test.dart` | [`test/access/f04_operation_mode_test.dart`](../../test/access/f04_operation_mode_test.dart) |
| `test/f04_owner_binding_test.dart` | [`test/access/f04_owner_binding_test.dart`](../../test/access/f04_owner_binding_test.dart) |
| `test/f04_repository_guards_test.dart` | [`test/access/f04_repository_guards_test.dart`](../../test/access/f04_repository_guards_test.dart) |
| `test/f04_restore_authorization_test.dart` | [`test/backups/f04_restore_authorization_test.dart`](../../test/backups/f04_restore_authorization_test.dart) |
| `test/f04_restore_ownership_rules_test.dart` | [`test/backups/f04_restore_ownership_rules_test.dart`](../../test/backups/f04_restore_ownership_rules_test.dart) |
| `test/f04_rf03_late_operations_test.dart` | [`test/operations/f04_rf03_late_operations_test.dart`](../../test/operations/f04_rf03_late_operations_test.dart) |
| `test/f04_rf03_late_screen_test.dart` | [`test/operations/f04_rf03_late_screen_test.dart`](../../test/operations/f04_rf03_late_screen_test.dart) |
| `test/f04_rf13_reversal_audit_test.dart` | [`test/operations/f04_rf13_reversal_audit_test.dart`](../../test/operations/f04_rf13_reversal_audit_test.dart) |
| `test/f04_rf13_reversal_backup_test.dart` | [`test/backups/f04_rf13_reversal_backup_test.dart`](../../test/backups/f04_rf13_reversal_backup_test.dart) |
| `test/f06_dataset_test.dart` | [`test/union/sync/f06_dataset_test.dart`](../../test/union/sync/f06_dataset_test.dart) |
| `test/f06_reconciliation_integration_test.dart` | [`test/union/sync/f06_reconciliation_integration_test.dart`](../../test/union/sync/f06_reconciliation_integration_test.dart) |
| `test/f08_android_backup_rules_test.dart` | [`test/backups/f08_android_backup_rules_test.dart`](../../test/backups/f08_android_backup_rules_test.dart) |
| `test/f08_backup_encryption_test.dart` | [`test/backups/f08_backup_encryption_test.dart`](../../test/backups/f08_backup_encryption_test.dart) |
| `test/f08_backup_keyring_test.dart` | [`test/backups/f08_backup_keyring_test.dart`](../../test/backups/f08_backup_keyring_test.dart) |
| `test/f08_late_draft_photos_test.dart` | [`test/operations/f08_late_draft_photos_test.dart`](../../test/operations/f08_late_draft_photos_test.dart) |
| `test/f08_prev_01_previo_ui_test.dart` | [`test/backups/f08_prev_01_previo_ui_test.dart`](../../test/backups/f08_prev_01_previo_ui_test.dart) |
| `test/f08_prev_01_reproduccion_test.dart` | [`test/backups/f08_prev_01_reproduccion_test.dart`](../../test/backups/f08_prev_01_reproduccion_test.dart) |
| `test/f08_prev_01_rollback_verification_test.dart` | [`test/backups/f08_prev_01_rollback_verification_test.dart`](../../test/backups/f08_prev_01_rollback_verification_test.dart) |
| `test/f08_recovery_key_owner_pin_test.dart` | [`test/backups/f08_recovery_key_owner_pin_test.dart`](../../test/backups/f08_recovery_key_owner_pin_test.dart) |
| `test/f08_recovery_key_screen_test.dart` | [`test/backups/f08_recovery_key_screen_test.dart`](../../test/backups/f08_recovery_key_screen_test.dart) |
| `test/f08_restore_safety_copies_test.dart` | [`test/backups/f08_restore_safety_copies_test.dart`](../../test/backups/f08_restore_safety_copies_test.dart) |
| `test/f08_screen_secure_test.dart` | [`test/backups/f08_screen_secure_test.dart`](../../test/backups/f08_screen_secure_test.dart) |
| `test/f10_backup_extract_limits_test.dart` | [`test/backups/f10_backup_extract_limits_test.dart`](../../test/backups/f10_backup_extract_limits_test.dart) |
| `test/f10_compat_129_presentacion_test.dart` | [`test/app/f10_compat_129_presentacion_test.dart`](../../test/app/f10_compat_129_presentacion_test.dart) |
| `test/f10_compra_destinatario_explicito_test.dart` | [`test/purchases/f10_compra_destinatario_explicito_test.dart`](../../test/purchases/f10_compra_destinatario_explicito_test.dart) |
| `test/f10_d03_anulaciones_demostradas_test.dart` | [`test/operations/f10_d03_anulaciones_demostradas_test.dart`](../../test/operations/f10_d03_anulaciones_demostradas_test.dart) |
| `test/f10_d03_existencia_historica_form_test.dart` | [`test/applications/f10_d03_existencia_historica_form_test.dart`](../../test/applications/f10_d03_existencia_historica_form_test.dart) |
| `test/f10_d03_existencia_historica_test.dart` | [`test/applications/f10_d03_existencia_historica_test.dart`](../../test/applications/f10_d03_existencia_historica_test.dart) |
| `test/f10_d07_transferencia_sin_deuda_test.dart` | [`test/transfers/f10_d07_transferencia_sin_deuda_test.dart`](../../test/transfers/f10_d07_transferencia_sin_deuda_test.dart) |
| `test/f10_legibility_97_test.dart` | [`test/presentation/f10_legibility_97_test.dart`](../../test/presentation/f10_legibility_97_test.dart) |
| `test/f10_localizacion_selector_fecha_test.dart` | [`test/campaigns/f10_localizacion_selector_fecha_test.dart`](../../test/campaigns/f10_localizacion_selector_fecha_test.dart) |
| `test/f10_mensajes_autorizacion_test.dart` | [`test/operations/f10_mensajes_autorizacion_test.dart`](../../test/operations/f10_mensajes_autorizacion_test.dart) |
| `test/f10_restore_wal_rollback_test.dart` | [`test/backups/f10_restore_wal_rollback_test.dart`](../../test/backups/f10_restore_wal_rollback_test.dart) |
| `test/f10_sync_release_refresh_test.dart` | [`test/union/sync/f10_sync_release_refresh_test.dart`](../../test/union/sync/f10_sync_release_refresh_test.dart) |
| `test/f10_sync_textos_confirmacion_test.dart` | [`test/union/sync/f10_sync_textos_confirmacion_test.dart`](../../test/union/sync/f10_sync_textos_confirmacion_test.dart) |
| `test/f10_sync_version_mismatch_resume_test.dart` | [`test/union/sync/f10_sync_version_mismatch_resume_test.dart`](../../test/union/sync/f10_sync_version_mismatch_resume_test.dart) |
| `test/f10_ux_dsux_fixture_test.dart` | [`test/app/f10_ux_dsux_fixture_test.dart`](../../test/app/f10_ux_dsux_fixture_test.dart) |
| `test/f10_x01_aplicacion_productos_test.dart` | [`test/applications/f10_x01_aplicacion_productos_test.dart`](../../test/applications/f10_x01_aplicacion_productos_test.dart) |
| `test/f10_x01_inicio_mas_test.dart` | [`test/app/f10_x01_inicio_mas_test.dart`](../../test/app/f10_x01_inicio_mas_test.dart) |
| `test/f10_x01_pagador_titular_test.dart` | [`test/accounts/f10_x01_pagador_titular_test.dart`](../../test/accounts/f10_x01_pagador_titular_test.dart) |
| `test/f10_x01_pago_datos_test.dart` | [`test/accounts/f10_x01_pago_datos_test.dart`](../../test/accounts/f10_x01_pago_datos_test.dart) |
| `test/f10_x01_pago_revision_test.dart` | [`test/accounts/f10_x01_pago_revision_test.dart`](../../test/accounts/f10_x01_pago_revision_test.dart) |
| `test/f10_x01_regresiones_test.dart` | [`test/app/f10_x01_regresiones_test.dart`](../../test/app/f10_x01_regresiones_test.dart) |
| `test/f12_est_07_estimation_copy_test.dart` | [`test/union/estimation/f12_est_07_estimation_copy_test.dart`](../../test/union/estimation/f12_est_07_estimation_copy_test.dart) |
| `test/f12_est_07_estimation_restart_test.dart` | [`test/union/estimation/f12_est_07_estimation_restart_test.dart`](../../test/union/estimation/f12_est_07_estimation_restart_test.dart) |
| `test/f12_est_07_estimation_service_test.dart` | [`test/union/estimation/f12_est_07_estimation_service_test.dart`](../../test/union/estimation/f12_est_07_estimation_service_test.dart) |
| `test/f12_est_07_estimation_ui_test.dart` | [`test/union/estimation/f12_est_07_estimation_ui_test.dart`](../../test/union/estimation/f12_est_07_estimation_ui_test.dart) |
| `test/first_activation_coordinator_test.dart` | [`test/access/first_activation_coordinator_test.dart`](../../test/access/first_activation_coordinator_test.dart) |
| `test/first_activation_screen_test.dart` | [`test/access/first_activation_screen_test.dart`](../../test/access/first_activation_screen_test.dart) |
| `test/fix_aplicacion_costo_cargo_test.dart` | [`test/applications/fix_aplicacion_costo_cargo_test.dart`](../../test/applications/fix_aplicacion_costo_cargo_test.dart) |
| `test/fix_aplicacion_dosis_area_test.dart` | [`test/applications/fix_aplicacion_dosis_area_test.dart`](../../test/applications/fix_aplicacion_dosis_area_test.dart) |
| `test/fix_aplicacion_hoja_existencias_test.dart` | [`test/applications/fix_aplicacion_hoja_existencias_test.dart`](../../test/applications/fix_aplicacion_hoja_existencias_test.dart) |
| `test/fix_inventario_movimientos_test.dart` | [`test/inventory/fix_inventario_movimientos_test.dart`](../../test/inventory/fix_inventario_movimientos_test.dart) |
| `test/form_route_isolation_test.dart` | [`test/app/form_route_isolation_test.dart`](../../test/app/form_route_isolation_test.dart) |
| `test/formatting_and_labels_test.dart` | [`test/domain/formatting_and_labels_test.dart`](../../test/domain/formatting_and_labels_test.dart) |
| `test/hierarchical_navigation_test.dart` | [`test/app/hierarchical_navigation_test.dart`](../../test/app/hierarchical_navigation_test.dart) |
| `test/ind_a_modo_individual_test.dart` | [`test/access/ind_a_modo_individual_test.dart`](../../test/access/ind_a_modo_individual_test.dart) |
| `test/ind_b_almacen_actividad_test.dart` | [`test/app/ind_b_almacen_actividad_test.dart`](../../test/app/ind_b_almacen_actividad_test.dart) |
| `test/ind_c_chacos_reads_test.dart` | [`test/farms/ind_c_chacos_reads_test.dart`](../../test/farms/ind_c_chacos_reads_test.dart) |
| `test/ind_c_chacos_ui_test.dart` | [`test/farms/ind_c_chacos_ui_test.dart`](../../test/farms/ind_c_chacos_ui_test.dart) |
| `test/ind_orq_test.dart` | [`test/app/ind_orq_test.dart`](../../test/app/ind_orq_test.dart) |
| `test/ind_personal_presentation_test.dart` | [`test/access/ind_personal_presentation_test.dart`](../../test/access/ind_personal_presentation_test.dart) |
| `test/installation_client_id_store_test.dart` | [`test/access/installation_client_id_store_test.dart`](../../test/access/installation_client_id_store_test.dart) |
| `test/local_confirmation_migration_test.dart` | [`test/operations/local_confirmation_migration_test.dart`](../../test/operations/local_confirmation_migration_test.dart) |
| `test/migration_test.dart` | [`test/database/migration_test.dart`](../../test/database/migration_test.dart) |
| `test/money_test.dart` | [`test/domain/money_test.dart`](../../test/domain/money_test.dart) |
| `test/navigation_test.dart` | [`test/app/navigation_test.dart`](../../test/app/navigation_test.dart) |
| `test/need_sync_payload_test.dart` | [`test/union/needs/need_sync_payload_test.dart`](../../test/union/needs/need_sync_payload_test.dart) |
| `test/needs_validity_and_round_version_test.dart` | [`test/union/needs/needs_validity_and_round_version_test.dart`](../../test/union/needs/needs_validity_and_round_version_test.dart) |
| `test/numeric_input_test.dart` | [`test/domain/numeric_input_test.dart`](../../test/domain/numeric_input_test.dart) |
| `test/oe3_auth_01_403_404_entorno_test.dart` | [`test/access/oe3_auth_01_403_404_entorno_test.dart`](../../test/access/oe3_auth_01_403_404_entorno_test.dart) |
| `test/oe3_f04_close_01_necesidad_futura_test.dart` | [`test/union/needs/oe3_f04_close_01_necesidad_futura_test.dart`](../../test/union/needs/oe3_f04_close_01_necesidad_futura_test.dart) |
| `test/oe3_fab_sincronizacion_test.dart` | [`test/union/sync/oe3_fab_sincronizacion_test.dart`](../../test/union/sync/oe3_fab_sincronizacion_test.dart) |
| `test/oe3_rec008_camara_doble_test.dart` | [`test/purchases/oe3_rec008_camara_doble_test.dart`](../../test/purchases/oe3_rec008_camara_doble_test.dart) |
| `test/oe3_rec009_pago_guardas_test.dart` | [`test/accounts/oe3_rec009_pago_guardas_test.dart`](../../test/accounts/oe3_rec009_pago_guardas_test.dart) |
| `test/oe3_sync_query_message_test.dart` | [`test/union/sync/oe3_sync_query_message_test.dart`](../../test/union/sync/oe3_sync_query_message_test.dart) |
| `test/oe3_transfer_decimal_test.dart` | [`test/transfers/oe3_transfer_decimal_test.dart`](../../test/transfers/oe3_transfer_decimal_test.dart) |
| `test/operation_mode_aviso_compras_conjuntas_test.dart` | [`test/access/operation_mode_aviso_compras_conjuntas_test.dart`](../../test/access/operation_mode_aviso_compras_conjuntas_test.dart) |
| `test/operation_mode_leave_during_save_test.dart` | [`test/access/operation_mode_leave_during_save_test.dart`](../../test/access/operation_mode_leave_during_save_test.dart) |
| `test/operation_mode_onboarding_test.dart` | [`test/access/operation_mode_onboarding_test.dart`](../../test/access/operation_mode_onboarding_test.dart) |
| `test/outbox_repository_test.dart` | [`test/union/sync/outbox_repository_test.dart`](../../test/union/sync/outbox_repository_test.dart) |
| `test/payment_dialog_test.dart` | [`test/accounts/payment_dialog_test.dart`](../../test/accounts/payment_dialog_test.dart) |
| `test/personal_mode_flows_test.dart` | [`test/access/personal_mode_flows_test.dart`](../../test/access/personal_mode_flows_test.dart) |
| `test/plan_application_area_precision_test.dart` | [`test/planning/plan_application_area_precision_test.dart`](../../test/planning/plan_application_area_precision_test.dart) |
| `test/plan_lifecycle_test.dart` | [`test/planning/plan_lifecycle_test.dart`](../../test/planning/plan_lifecycle_test.dart) |
| `test/plan_lifecycle_ui_test.dart` | [`test/planning/plan_lifecycle_ui_test.dart`](../../test/planning/plan_lifecycle_ui_test.dart) |
| `test/purchases_access_test.dart` | [`test/access/purchases_access_test.dart`](../../test/access/purchases_access_test.dart) |
| `test/rdm2_a_hoja_compra_test.dart` | [`test/purchases/rdm2_a_hoja_compra_test.dart`](../../test/purchases/rdm2_a_hoja_compra_test.dart) |
| `test/rdm2_b_almacen_detalle_test.dart` | [`test/inventory/rdm2_b_almacen_detalle_test.dart`](../../test/inventory/rdm2_b_almacen_detalle_test.dart) |
| `test/rdm2_c_buscador_test.dart` | [`test/accounts/rdm2_c_buscador_test.dart`](../../test/accounts/rdm2_c_buscador_test.dart) |
| `test/rdm2_c_pago_titular_test.dart` | [`test/accounts/rdm2_c_pago_titular_test.dart`](../../test/accounts/rdm2_c_pago_titular_test.dart) |
| `test/rdm2_c_pdf_estado_cuenta_test.dart` | [`test/accounts/rdm2_c_pdf_estado_cuenta_test.dart`](../../test/accounts/rdm2_c_pdf_estado_cuenta_test.dart) |
| `test/rdm2_c_personas_areas_test.dart` | [`test/accounts/rdm2_c_personas_areas_test.dart`](../../test/accounts/rdm2_c_personas_areas_test.dart) |
| `test/rdm_a_personas_pago_test.dart` | [`test/accounts/rdm_a_personas_pago_test.dart`](../../test/accounts/rdm_a_personas_pago_test.dart) |
| `test/rdm_c_union_screen_test.dart` | [`test/union/sync/rdm_c_union_screen_test.dart`](../../test/union/sync/rdm_c_union_screen_test.dart) |
| `test/rdm_flotante_no_tapa_test.dart` | [`test/app/rdm_flotante_no_tapa_test.dart`](../../test/app/rdm_flotante_no_tapa_test.dart) |
| `test/rdm_registrar_relee_test.dart` | [`test/app/rdm_registrar_relee_test.dart`](../../test/app/rdm_registrar_relee_test.dart) |
| `test/rdm_textos_autor_test.dart` | [`test/app/rdm_textos_autor_test.dart`](../../test/app/rdm_textos_autor_test.dart) |
| `test/read_models_test.dart` | [`test/database/read_models_test.dart`](../../test/database/read_models_test.dart) |
| `test/rec_008_invoice_viewer_test.dart` | [`test/purchases/rec_008_invoice_viewer_test.dart`](../../test/purchases/rec_008_invoice_viewer_test.dart) |
| `test/rec_015_logbook_profile_test.dart` | [`test/operations/rec_015_logbook_profile_test.dart`](../../test/operations/rec_015_logbook_profile_test.dart) |
| `test/rec_016_export_coherence_test.dart` | [`test/reports/rec_016_export_coherence_test.dart`](../../test/reports/rec_016_export_coherence_test.dart) |
| `test/rec_019_restore_legacy_schema_test.dart` | [`test/backups/rec_019_restore_legacy_schema_test.dart`](../../test/backups/rec_019_restore_legacy_schema_test.dart) |
| `test/rec_039_schema_constraints_test.dart` | [`test/database/rec_039_schema_constraints_test.dart`](../../test/database/rec_039_schema_constraints_test.dart) |
| `test/rec_039_sqlite_abort_test.dart` | [`test/database/rec_039_sqlite_abort_test.dart`](../../test/database/rec_039_sqlite_abort_test.dart) |
| `test/rec_040_catalog_archive_rename_test.dart` | [`test/catalogs/rec_040_catalog_archive_rename_test.dart`](../../test/catalogs/rec_040_catalog_archive_rename_test.dart) |
| `test/rec_043_purchase_rules_test.dart` | [`test/purchases/rec_043_purchase_rules_test.dart`](../../test/purchases/rec_043_purchase_rules_test.dart) |
| `test/rec_046_051_net_figures_test.dart` | [`test/accounts/rec_046_051_net_figures_test.dart`](../../test/accounts/rec_046_051_net_figures_test.dart) |
| `test/rec_046_inventory_detail_test.dart` | [`test/inventory/rec_046_inventory_detail_test.dart`](../../test/inventory/rec_046_inventory_detail_test.dart) |
| `test/rec_047_application_rules_test.dart` | [`test/applications/rec_047_application_rules_test.dart`](../../test/applications/rec_047_application_rules_test.dart) |
| `test/rec_048_transfer_guards_test.dart` | [`test/transfers/rec_048_transfer_guards_test.dart`](../../test/transfers/rec_048_transfer_guards_test.dart) |
| `test/rec_050_reversal_rules_test.dart` | [`test/operations/rec_050_reversal_rules_test.dart`](../../test/operations/rec_050_reversal_rules_test.dart) |
| `test/refresh_guard_test.dart` | [`test/access/refresh_guard_test.dart`](../../test/access/refresh_guard_test.dart) |
| `test/regression_widget_test.dart` | [`test/app/regression_widget_test.dart`](../../test/app/regression_widget_test.dart) |
| `test/remote_backup_client_test.dart` | [`test/backups/remote_backup_client_test.dart`](../../test/backups/remote_backup_client_test.dart) |
| `test/remote_session_coordinator_test.dart` | [`test/access/remote_session_coordinator_test.dart`](../../test/access/remote_session_coordinator_test.dart) |
| `test/remote_session_screen_test.dart` | [`test/access/remote_session_screen_test.dart`](../../test/access/remote_session_screen_test.dart) |
| `test/report_composer_test.dart` | [`test/reports/report_composer_test.dart`](../../test/reports/report_composer_test.dart) |
| `test/report_export_service_test.dart` | [`test/reports/report_export_service_test.dart`](../../test/reports/report_export_service_test.dart) |
| `test/report_pdf_test.dart` | [`test/reports/report_pdf_test.dart`](../../test/reports/report_pdf_test.dart) |
| `test/report_reads_characterization_test.dart` | [`test/reports/report_reads_characterization_test.dart`](../../test/reports/report_reads_characterization_test.dart) |
| `test/report_storage_test.dart` | [`test/reports/report_storage_test.dart`](../../test/reports/report_storage_test.dart) |
| `test/report_xlsx_test.dart` | [`test/reports/report_xlsx_test.dart`](../../test/reports/report_xlsx_test.dart) |
| `test/reports_screen_test.dart` | [`test/reports/reports_screen_test.dart`](../../test/reports/reports_screen_test.dart) |
| `test/reports_test.dart` | [`test/reports/reports_test.dart`](../../test/reports/reports_test.dart) |
| `test/repository_test.dart` | [`test/database/repository_test.dart`](../../test/database/repository_test.dart) |
| `test/responsive_v5_test.dart` | [`test/app/responsive_v5_test.dart`](../../test/app/responsive_v5_test.dart) |
| `test/schema_equivalence_test.dart` | [`test/database/schema_equivalence_test.dart`](../../test/database/schema_equivalence_test.dart) |
| `test/secure_session_store_test.dart` | [`test/access/secure_session_store_test.dart`](../../test/access/secure_session_store_test.dart) |
| `test/set_state_contract_test.dart` | [`test/presentation/set_state_contract_test.dart`](../../test/presentation/set_state_contract_test.dart) |
| `test/sync_code_presentation_test.dart` | [`test/union/sync/sync_code_presentation_test.dart`](../../test/union/sync/sync_code_presentation_test.dart) |
| `test/sync_global_ids_test.dart` | [`test/union/sync/sync_global_ids_test.dart`](../../test/union/sync/sync_global_ids_test.dart) |
| `test/sync_intention_planner_test.dart` | [`test/union/sync/sync_intention_planner_test.dart`](../../test/union/sync/sync_intention_planner_test.dart) |
| `test/sync_retry_worker_test.dart` | [`test/union/sync/sync_retry_worker_test.dart`](../../test/union/sync/sync_retry_worker_test.dart) |
| `test/sync_screens_test.dart` | [`test/union/sync/sync_screens_test.dart`](../../test/union/sync/sync_screens_test.dart) |
| `test/sync_simulated_central_test.dart` | [`test/union/sync/sync_simulated_central_test.dart`](../../test/union/sync/sync_simulated_central_test.dart) |
| `test/sync_wire_test.dart` | [`test/union/sync/sync_wire_test.dart`](../../test/union/sync/sync_wire_test.dart) |
| `test/txt_rutas_textos_test.dart` | [`test/app/txt_rutas_textos_test.dart`](../../test/app/txt_rutas_textos_test.dart) |
| `test/typed_reads_parity_test.dart` | [`test/database/typed_reads_parity_test.dart`](../../test/database/typed_reads_parity_test.dart) |
| `test/ui_polish_test.dart` | [`test/presentation/ui_polish_test.dart`](../../test/presentation/ui_polish_test.dart) |
| `test/union_refresh_test.dart` | [`test/union/sync/union_refresh_test.dart`](../../test/union/sync/union_refresh_test.dart) |
| `test/ux_altas_en_contexto_test.dart` | [`test/catalogs/ux_altas_en_contexto_test.dart`](../../test/catalogs/ux_altas_en_contexto_test.dart) |
| `test/ux_altas_teclado_test.dart` | [`test/catalogs/ux_altas_teclado_test.dart`](../../test/catalogs/ux_altas_teclado_test.dart) |
| `test/ux_c1_correcciones_test.dart` | [`test/app/ux_c1_correcciones_test.dart`](../../test/app/ux_c1_correcciones_test.dart) |
| `test/ux_c1_detalle_compra_test.dart` | [`test/purchases/ux_c1_detalle_compra_test.dart`](../../test/purchases/ux_c1_detalle_compra_test.dart) |
| `test/ux_f12_estado_cuenta_y_nombres_test.dart` | [`test/accounts/ux_f12_estado_cuenta_y_nombres_test.dart`](../../test/accounts/ux_f12_estado_cuenta_y_nombres_test.dart) |
| `test/uxj_a_navegacion_test.dart` | [`test/app/uxj_a_navegacion_test.dart`](../../test/app/uxj_a_navegacion_test.dart) |
| `test/uxj_b_altas_vencimiento_test.dart` | [`test/catalogs/uxj_b_altas_vencimiento_test.dart`](../../test/catalogs/uxj_b_altas_vencimiento_test.dart) |
| `test/uxj_c_consumo_vinculos_test.dart` | [`test/union/bindings/uxj_c_consumo_vinculos_test.dart`](../../test/union/bindings/uxj_c_consumo_vinculos_test.dart) |
| `test/v4_repository_test.dart` | [`test/database/v4_repository_test.dart`](../../test/database/v4_repository_test.dart) |
| `test/v5_domain_test.dart` | [`test/domain/v5_domain_test.dart`](../../test/domain/v5_domain_test.dart) |
| `test/voice_application_draft_test.dart` | [`test/voice_draft/voice_application_draft_test.dart`](../../test/voice_draft/voice_application_draft_test.dart) |
| `test/voice_benchmark_report_test.dart` | [`test/voice/voice_benchmark_report_test.dart`](../../test/voice/voice_benchmark_report_test.dart) |
| `test/voice_draft_flow_test.dart` | [`test/voice_draft/voice_draft_flow_test.dart`](../../test/voice_draft/voice_draft_flow_test.dart) |
| `test/voice_plan_application_draft_test.dart` | [`test/voice_draft/voice_plan_application_draft_test.dart`](../../test/voice_draft/voice_plan_application_draft_test.dart) |
| `test/voice_planning_draft_test.dart` | [`test/voice_draft/voice_planning_draft_test.dart`](../../test/voice_draft/voice_planning_draft_test.dart) |
| `test/voice_purchase_draft_test.dart` | [`test/voice_draft/voice_purchase_draft_test.dart`](../../test/voice_draft/voice_purchase_draft_test.dart) |
| `test/volume_test.dart` | [`test/database/volume_test.dart`](../../test/database/volume_test.dart) |
| `test/widget_test.dart` | [`test/app/widget_test.dart`](../../test/app/widget_test.dart) |
