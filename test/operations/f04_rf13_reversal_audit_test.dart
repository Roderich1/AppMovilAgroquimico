// RF-13 (docs/architecture/F04_RF13_RF03_ACTOR_Y_TARDIAS.md §1): reversión
// autorizada por el titular, con motivo, efectos, auditoría y referencias en
// una transacción; sin autorización válida no se escribe nada.
import 'package:agroquimicos/data/agro_repository.dart';
import 'package:agroquimicos/data/database/app_database.dart';
import 'package:agroquimicos/data/access/owner_binding_store.dart';
import 'package:agroquimicos/services/auth/local_owner_credential.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/f04_app_access.dart';
import '../support/f04_mode_fixtures.dart';
import '../support/f04_owner_pin.dart';

class _Fixture {
  _Fixture(this.database, this.repo, this.household, this.binding, this.pin);
  final AppDatabase database;
  final AgroRepository repo;
  final Household household;
  final OwnerBindingContext binding;
  final TestOwnerPin pin;
  LocalOwnerCredential get credential => pin.credential;

  Future<OwnerAuthorization> authorize(
    AuthorizationPurpose purpose,
    String subjectRef, {
    OwnerBindingContext? binding,
  }) => credential.verify(
    pin: '284917',
    purpose: purpose,
    subjectRef: subjectRef,
    binding: binding ?? this.binding,
  );

  Future<Map<String, List<Map<String, Object?>>>> dump() async =>
      dumpTables(await database.database);
}

Future<_Fixture> _fixture({String path = inMemoryDatabasePath}) async {
  final database = openDb(path);
  final bound = await seedActivatedInstallation(database);
  late TestOwnerPin pin;
  final repo = AgroRepository(database, ownerCredential: () => pin.credential);
  final household = await seedHousehold(repo);
  final binding = OwnerBindingContext(
    bindingId: bound.id,
    personId: bound.personId,
    scope: memberA,
  );
  pin = await TestOwnerPin.enrolled(binding);
  return _Fixture(database, repo, household, binding, pin);
}

void main() {
  sqfliteFfiInit();

  test(
    'v22 conserva el historial y los efectos auditados con PIN de v21',
    () async {
      final path = await tempDbPath('audit_v21');
      final f = await _fixture(path: path);
      final h = f.household;
      await h.buy(h.titular, 5000);
      final id = await h.apply(h.titular, h.titularFarm, 2000);
      await f.repo.reverseApplication(
        id,
        reason: 'Anulación previa a la actualización',
        authorization: await f.authorize(
          AuthorizationPurpose.reverseApplication,
          'application:$id',
        ),
      );
      final before = await f.dump();
      final old = await f.database.database;
      await old.execute('PRAGMA user_version = 21');
      await f.database.close();

      final migrated = openDb(path);
      addTearDown(migrated.close);
      final db = await migrated.database;
      expect(await dumpTables(db), before);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(
        (await db.query('reversal_audit')).single['actor_method'],
        'LOCAL_PIN',
      );
      await expectLater(
        db.update('reversal_audit', {'reason': 'Otro motivo'}),
        throwsA(isA<DatabaseException>()),
      );
    },
  );

  test('an authorized application reversal writes effects, audit and references together', () async {
    final f = await _fixture();
    final h = f.household;
    await h.buy(h.titular, 5000);
    final applicationId = await h.apply(h.titular, h.titularFarm, 2000);
    final auth = await f.authorize(
      AuthorizationPurpose.reverseApplication,
      'application:$applicationId',
    );

    await f.repo.reverseApplication(
      applicationId,
      reason: '  Dosis registrada por error  ',
      authorization: auth,
    );

    final db = await f.database.database;
    final audit = (await db.query('reversal_audit')).single;
    expect(audit['operation_type'], 'APPLICATION');
    expect(audit['operation_id'], applicationId);
    expect(audit['reason'], 'Dosis registrada por error');
    expect(audit['original_person_id'], h.titular);
    expect(
      audit['original_effective_date'],
      DateTime.utc(2026, 2, 1).toIso8601String(),
    );
    expect(audit['actor_person_id'], f.binding.personId);
    expect(audit['actor_binding_id'], f.binding.bindingId);
    expect(audit['actor_member_id'], memberA.memberId);
    expect(audit['actor_tenant_id'], memberA.tenantId);
    expect(audit['actor_method'], 'LOCAL_PIN');
    expect(audit['credential_enrolment_ref'], auth.enrolmentId);
    expect((audit['reversal_ref']! as String).length, 36);
    // The original operation is not reassigned.
    final application = (await db.query(
      'applications',
      where: 'id=?',
      whereArgs: [applicationId],
    )).single;
    expect(application['person_id'], h.titular);
    expect(application['status'], 'REVERSED');
    // Every compensating row is referenced, and only those.
    final effects = await db.query('reversal_audit_effects', orderBy: 'id');
    final movements = await db.query(
      'inventory_movements',
      where: "reference_type='APPLICATION_REVERSAL' AND reference_id=?",
      whereArgs: [applicationId],
    );
    final consumptions = await db.rawQuery(
      'SELECT c.id FROM application_consumptions c JOIN application_items i '
      'ON i.id=c.application_item_id WHERE i.application_id=?',
      [applicationId],
    );
    expect(
      effects
          .where((e) => e['table_name'] == 'inventory_movements')
          .map((e) => e['row_id'])
          .toSet(),
      movements.map((m) => m['id']).toSet(),
    );
    expect(
      effects
          .where((e) => e['table_name'] == 'application_consumptions')
          .map((e) => e['row_id'])
          .toSet(),
      consumptions.map((c) => c['id']).toSet(),
    );
    expect(movements, isNotEmpty);
    final stored = await f.repo.reversalAudit('APPLICATION', applicationId);
    expect(stored!['reversal_ref'], audit['reversal_ref']);
  });

  test(
    'a purchase reversal records lots, movements and no single responsible',
    () async {
      final f = await _fixture();
      final h = f.household;
      final purchaseId = await h.buy(h.titular, 5000);
      await f.repo.reversePurchase(
        purchaseId,
        reason: 'Factura duplicada',
        authorization: await f.authorize(
          AuthorizationPurpose.reversePurchase,
          'purchase:$purchaseId',
        ),
      );
      final db = await f.database.database;
      final audit = (await db.query('reversal_audit')).single;
      expect(audit['operation_type'], 'PURCHASE');
      expect(audit['original_person_id'], isNull);
      final tables = (await db.query('reversal_audit_effects'))
          .map((e) => e['table_name'])
          .toSet();
      expect(tables, containsAll(['inventory_movements', 'inventory_lots']));
    },
  );

  // A missing authorization does not compile: the parameter is required and
  // non-nullable. These are the authorizations that exist but are not valid.
  group('without a valid authorization nothing is written', () {
    for (final (label, build)
        in <(String, Future<OwnerAuthorization> Function(_Fixture, int))>[
          (
            'another purpose',
            (f, id) => f.authorize(
              AuthorizationPurpose.reversePurchase,
              'application:$id',
            ),
          ),
          (
            'another subject',
            (f, id) => f.authorize(
              AuthorizationPurpose.reverseApplication,
              'application:${id + 1}',
            ),
          ),
          (
            'another binding (restored base)',
            (f, id) => f.authorize(
              AuthorizationPurpose.reverseApplication,
              'application:$id',
              binding: OwnerBindingContext(
                bindingId: f.binding.bindingId + 9,
                personId: f.binding.personId,
                scope: memberA,
              ),
            ),
          ),
        ]) {
      test(label, () async {
        final f = await _fixture();
        final h = f.household;
        await h.buy(h.titular, 5000);
        final id = await h.apply(h.titular, h.titularFarm, 2000);
        final auth = await build(f, id);
        final before = await f.dump();
        await expectLater(
          f.repo.reverseApplication(id, reason: 'motivo', authorization: auth),
          throwsA(isA<OwnerAuthorizationRejected>()),
        );
        expect(await f.dump(), before);
      });
    }

    test('an empty reason', () async {
      final f = await _fixture();
      final h = f.household;
      await h.buy(h.titular, 5000);
      final id = await h.apply(h.titular, h.titularFarm, 2000);
      final auth = await f.authorize(
        AuthorizationPurpose.reverseApplication,
        'application:$id',
      );
      final before = await f.dump();
      await expectLater(
        f.repo.reverseApplication(id, reason: '   ', authorization: auth),
        throwsA(isA<BusinessRuleException>()),
      );
      expect(await f.dump(), before);
    });
  });

  test('an audited reversal leaves every sync table untouched', () async {
    final f = await _fixture();
    final h = f.household;
    await h.buy(h.titular, 5000);
    final applicationId = await h.apply(h.titular, h.titularFarm, 2000);
    Map<String, List<Map<String, Object?>>> syncTables(
      Map<String, List<Map<String, Object?>>> dump,
    ) => {
      for (final e in dump.entries)
        if (e.key.startsWith('sync_')) e.key: e.value,
    };
    final before = syncTables(await f.dump());
    expect(before, isNotEmpty);

    await f.repo.reverseApplication(
      applicationId,
      reason: 'Dosis registrada por error',
      authorization: await f.authorize(
        AuthorizationPurpose.reverseApplication,
        'application:$applicationId',
      ),
    );

    expect(syncTables(await f.dump()), before);
  });

  group('authority of the authorization', () {
    Future<(_Fixture, int)> withApplication() async {
      final f = await _fixture();
      final h = f.household;
      await h.buy(h.titular, 5000);
      return (f, await h.apply(h.titular, h.titularFarm, 2000));
    }

    Future<void> rejected(_Fixture f, Future<void> Function() action) async {
      final before = await f.dump();
      await expectLater(action(), throwsA(isA<OwnerAuthorizationRejected>()));
      expect(await f.dump(), before);
    }

    test('verify → reset the PIN → the earlier authorization is refused, base and audit intact', () async {
      final (f, applicationId) = await withApplication();
      final earlier = await f.authorize(
        AuthorizationPurpose.reverseApplication,
        'application:$applicationId',
      );
      await f.pin.reset('583920');
      await rejected(
        f,
        () => f.repo.reverseApplication(
          applicationId,
          reason: 'Dosis registrada por error',
          authorization: earlier,
        ),
      );
      final db = await f.database.database;
      expect(await db.query('reversal_audit'), isEmpty);
    });

    test('an authorization from a credential on another storage is refused (direct call)', () async {
      final (f, applicationId) = await withApplication();
      // Any code can build its own credential with stub online verification
      // and a PIN of its choice; it is not the installation's PIN.
      final fabricated = await TestOwnerPin.enrolled(f.binding);
      final forged = await fabricated.credential.verify(
        pin: '284917',
        purpose: AuthorizationPurpose.reverseApplication,
        subjectRef: 'application:$applicationId',
        binding: f.binding,
      );
      await rejected(
        f,
        () => f.repo.reverseApplication(
          applicationId,
          reason: 'Dosis registrada por error',
          authorization: forged,
        ),
      );
    });

    test('a repository without the installation enrolment refuses every authorization', () async {
      final (f, applicationId) = await withApplication();
      final auth = await f.authorize(
        AuthorizationPurpose.reverseApplication,
        'application:$applicationId',
      );
      await rejected(
        f,
        () => AgroRepository(f.database).reverseApplication(
          applicationId,
          reason: 'Dosis registrada por error',
          authorization: auth,
        ),
      );
    });

    test('a reset racing the reversal: either applied under the old PIN or refused with nothing written', () async {
      final (f, applicationId) = await withApplication();
      final oldEnrolment = await f.pin.enrolment();
      final auth = await f.authorize(
        AuthorizationPurpose.reverseApplication,
        'application:$applicationId',
      );
      final before = await f.dump();
      final outcome = await Future.wait<Object?>([
        f.repo
            .reverseApplication(
              applicationId,
              reason: 'Dosis registrada por error',
              authorization: auth,
            )
            .then<Object?>((_) => 'applied', onError: (Object e) => e),
        f.pin.reset('583920'),
      ]);
      final db = await f.database.database;
      final audit = await db.query('reversal_audit');
      if (outcome.first == 'applied') {
        expect(audit.single['credential_enrolment_ref'], oldEnrolment);
      } else {
        expect(outcome.first, isA<OwnerAuthorizationRejected>());
        expect(await f.dump(), before);
      }
      expect(await f.pin.enrolment(), isNot(oldEnrolment));
    });
  });

  test('a used authorization and a double tap produce one reversal', () async {
    final f = await _fixture();
    final h = f.household;
    await h.buy(h.titular, 5000);
    final id = await h.apply(h.titular, h.titularFarm, 2000);
    final auth = await f.authorize(
      AuthorizationPurpose.reverseApplication,
      'application:$id',
    );
    final first = f.repo.reverseApplication(
      id,
      reason: 'motivo',
      authorization: auth,
    );
    final second = f.repo.reverseApplication(
      id,
      reason: 'motivo',
      authorization: auth,
    );
    await first;
    await expectLater(second, throwsA(isA<OwnerAuthorizationRejected>()));
    // A fresh authorization cannot reverse it again either.
    await expectLater(
      f.repo.reverseApplication(
        id,
        reason: 'otra vez',
        authorization: await f.authorize(
          AuthorizationPurpose.reverseApplication,
          'application:$id',
        ),
      ),
      throwsA(isA<BusinessRuleException>()),
    );
    final db = await f.database.database;
    expect(await db.query('reversal_audit'), hasLength(1));
  });

  test('a failure while writing the audit rolls back every effect', () async {
    final f = await _fixture();
    final h = f.household;
    await h.buy(h.titular, 5000);
    final id = await h.apply(h.titular, h.titularFarm, 2000);
    final db = await f.database.database;
    await db.execute(
      "CREATE TRIGGER test_fail BEFORE INSERT ON reversal_audit_effects "
      "BEGIN SELECT RAISE(ABORT, 'injected'); END",
    );
    final before = await f.dump();
    await expectLater(
      f.repo.reverseApplication(
        id,
        reason: 'motivo',
        authorization: await f.authorize(
          AuthorizationPurpose.reverseApplication,
          'application:$id',
        ),
      ),
      throwsA(anything),
    );
    expect(await f.dump(), before);
  });

  test('the audit is immutable', () async {
    final f = await _fixture();
    final h = f.household;
    final id = await h.buy(h.titular, 5000);
    await f.repo.reversePurchase(
      id,
      reason: 'motivo',
      authorization: await f.authorize(
        AuthorizationPurpose.reversePurchase,
        'purchase:$id',
      ),
    );
    final db = await f.database.database;
    await expectLater(
      db.update('reversal_audit', {'reason': 'x'}),
      throwsA(anything),
    );
    await expectLater(db.delete('reversal_audit'), throwsA(anything));
    await expectLater(db.delete('reversal_audit_effects'), throwsA(anything));
  });

  test(
    'a reversal from before v11 has no actor and nothing is inferred',
    () async {
      final f = await _fixture();
      final h = f.household;
      final id = await h.buy(h.titular, 5000);
      await f.repo.reversePurchaseUnauditedForTesting(id, reason: 'antiguo');
      expect(await f.repo.reversalAudit('PURCHASE', id), isNull);
      expect(
        await (await f.database.database).query('reversal_audit'),
        isEmpty,
      );
    },
  );

  test('a base without a bound titular cannot authorize new reversals but keeps operating', () async {
    final database = openDb(inMemoryDatabasePath);
    final repo = AgroRepository(database);
    final household = await seedHousehold(repo);
    final purchaseId = await household.buy(household.titular, 5000);
    final credential = TestOwnerPin.unenrolled();
    expect((await credential.status(null)).state, CredentialState.notEnrolled);
    expect(await OwnerBindingStore(database).activeBinding(), isNull);
    // Ordinary operations still work.
    await household.apply(household.titular, household.titularFarm, 1000);
    expect(purchaseId, greaterThan(0));
  });

  test('migration v10 → v11 keeps every row and adds empty tables', () async {
    final path = await tempDbPath('v10');
    final seed = AppDatabase(factory: databaseFactoryFfi, path: path);
    final household = await seedHousehold(AgroRepository(seed));
    final purchase = await household.buy(household.titular, 5000);
    await seed.repoReverse(purchase);
    await seed.close();
    await downgradeToV10(path);
    final old = await databaseFactoryFfi.openDatabase(path);
    final before = await dumpTables(old);
    await old.close();
    final migrated = openDb(path);
    final db = await migrated.database;
    // Migra hasta la versión vigente; v12 (F04-AV) sólo añade columnas que
    // nacen NULL y una tabla vacía.
    expect(
      (await db.rawQuery('PRAGMA user_version')).single.values.single,
      AppDatabase.schemaVersion,
    );
    final after = withoutV12(
      await dumpTables(
        db,
        except: {
          'reversal_audit',
          'reversal_audit_effects',
          'late_operation_drafts',
        },
      ),
    );
    expect(after, before);
    expect(await db.query('reversal_audit'), isEmpty);
    expect(await db.query('late_operation_drafts'), isEmpty);
  });
}

extension on AppDatabase {
  Future<void> repoReverse(int purchaseId) => AgroRepository(this)
      .reversePurchaseUnauditedForTesting(purchaseId, reason: 'antes de v11');
}
