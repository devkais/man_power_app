import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

import '../../../core/network/network_providers.dart';
import '../../../core/storage/preferences.dart';
import '../../../core/utils/business_clock.dart';
import '../../../core/utils/business_day.dart';
import '../../../shared/domain/avisos/aviso.dart';
import '../data/avisos_store.dart';

/// Una fuente de avisos: cualquier provider que entregue `List<Aviso>`.
typedef FuenteAvisos = ProviderListenable<List<Aviso>>;

/// Fuentes registradas. La bandeja no conoce las funciones: `app/avisos` las
/// inyecta al arrancar (ver `avisosOverrides`).
final fuentesDeAvisosProvider = Provider<List<FuenteAvisos>>((ref) => const []);

/// Lo que el usuario ya hizo con un aviso. Son valores independientes.
@immutable
class EstadoAviso {
  const EstadoAviso({
    this.hablado = false,
    this.leido = false,
    this.descartado = false,
  });

  /// La mascota ya lo dijo en una nube.
  final bool hablado;
  final bool leido;
  final bool descartado;

  EstadoAviso copyWith({bool? hablado, bool? leido, bool? descartado}) =>
      EstadoAviso(
        hablado: hablado ?? this.hablado,
        leido: leido ?? this.leido,
        descartado: descartado ?? this.descartado,
      );
}

/// Cuenta dueña de los avisos (`null` sin sesión). La inyecta `app/avisos`:
/// la bandeja no conoce el módulo de sesión.
final cuentaAvisosProvider = Provider<int?>((ref) => null);

final avisosStoreProvider = Provider<AvisosStore>(
  (ref) => AvisosStore(ref.watch(sharedPreferencesProvider)),
);

/// Estado de cada aviso por id, guardado por cuenta en el teléfono. Al
/// cambiar de cuenta o cerrar sesión se cambia de registro al instante: una
/// cuenta nunca ve ni pisa los avisos de otra.
class EstadosAvisosController extends Notifier<Map<String, EstadoAviso>> {
  int? _cuenta;

  @override
  Map<String, EstadoAviso> build() {
    ref.watch(sesionIdProvider);
    final cuenta = _cuenta = ref.watch(cuentaAvisosProvider);
    if (cuenta == null) return const {};
    final registros = ref
        .read(avisosStoreProvider)
        .leer(cuenta, ahora: BusinessClock.now());
    return {
      for (final MapEntry(:key, :value) in registros.entries)
        key: EstadoAviso(
          hablado: value.hablado,
          leido: value.leido,
          descartado: value.descartado,
        ),
    };
  }

  EstadoAviso de(String id) => state[id] ?? const EstadoAviso();

  // Un solo escritor: cada cambio actualiza el estado y escribe el registro
  // completo de la cuenta (la copia en memoria de SharedPreferences queda
  // al día en el acto, así no hay escrituras que se pisen).
  final _tocados = <String, DateTime>{};

  void _poner(String id, EstadoAviso Function(EstadoAviso) cambio) {
    state = {...state, id: cambio(de(id))};
    final cuenta = _cuenta;
    if (cuenta == null) return;
    final ahora = BusinessClock.now();
    _tocados[id] = ahora;
    final store = ref.read(avisosStoreProvider);
    final previos = store.leer(cuenta, ahora: ahora);
    store.guardar(cuenta, {
      for (final MapEntry(:key, :value) in state.entries)
        key: RegistroAviso(
          hablado: value.hablado,
          leido: value.leido,
          descartado: value.descartado,
          tocado: _tocados[key] ?? previos[key]?.tocado ?? ahora,
        ),
    });
  }

  void marcarHablado(String id) => _poner(id, (e) => e.copyWith(hablado: true));

  void marcarLeido(String id) => _poner(id, (e) => e.copyWith(leido: true));

  void descartar(String id) =>
      _poner(id, (e) => e.copyWith(descartado: true, leido: true));
}

final estadosAvisosProvider =
    NotifierProvider<EstadosAvisosController, Map<String, EstadoAviso>>(
      EstadosAvisosController.new,
    );

/// Avisos vigentes y no descartados, sin duplicados y en orden de prioridad.
final avisosProvider = Provider.autoDispose<List<Aviso>>((ref) {
  final estados = ref.watch(estadosAvisosProvider);
  // Hora de negocio (Bolivia), igual que `Aviso.vence`. Se vuelve a evaluar
  // al cambiar el día de negocio; los avisos vencen a medianoche.
  ref.watch(businessDayProvider);
  final ahora = BusinessClock.now();
  final porId = <String, Aviso>{};
  for (final fuente in ref.watch(fuentesDeAvisosProvider)) {
    for (final aviso in ref.watch(fuente)) {
      final vencido = aviso.vence != null && !aviso.vence!.isAfter(ahora);
      if (vencido || (estados[aviso.id]?.descartado ?? false)) continue;
      porId.putIfAbsent(aviso.id, () => aviso);
    }
  }
  return porId.values.toList()..sort(compararAvisos);
});

/// Avisos vigentes sin leer: el contador de la mascota.
final avisosNoLeidosProvider = Provider.autoDispose<int>((ref) {
  final estados = ref.watch(estadosAvisosProvider);
  return ref
      .watch(avisosProvider)
      .where((a) => !(estados[a.id]?.leido ?? false))
      .length;
});

/// El aviso que la mascota está diciendo ahora (o `null`).
///
/// Habla una vez por visita y una vez por evento. Una visita empieza al abrir
/// la app o al volver tras [pausaNuevaVisita] en segundo plano.
class NubeController extends Notifier<Aviso?> {
  static const pausaNuevaVisita = Duration(minutes: 15);

  bool _hablo = false;

  @override
  Aviso? build() {
    ref.watch(sesionIdProvider);
    _hablo = false;
    return null;
  }

  /// El aviso que hablaría ahora. Habla una vez por visita, salvo los avisos
  /// críticos e importantes que llegan después (p. ej. una versión nueva
  /// encontrada mientras usas la app): esos los dice igual, una vez cada uno.
  Aviso? candidato() {
    final estados = ref.read(estadosAvisosProvider);
    for (final a in ref.read(avisosProvider)) {
      final e = estados[a.id] ?? const EstadoAviso();
      if (!a.puedeHablar || e.hablado || e.leido) continue;
      if (_hablo && !_insiste(a)) continue;
      return a;
    }
    return null;
  }

  static bool _insiste(Aviso a) =>
      a.nivel == NivelAviso.critico || a.nivel == NivelAviso.importante;

  void hablar(Aviso aviso) {
    if (_hablo && !_insiste(aviso)) return;
    _hablo = true;
    ref.read(estadosAvisosProvider.notifier).marcarHablado(aviso.id);
    state = aviso;
  }

  void callar() => state = null;

  void nuevaVisita() => _hablo = false;
}

final nubeProvider = NotifierProvider<NubeController, Aviso?>(
  NubeController.new,
);

/// Preferencia "Mostrar mascota" (Perfil). Apagada, la mascota no flota y
/// los avisos quedan en la bandeja (y en el teléfono si corresponde).
class MostrarMascotaController extends Notifier<bool> {
  static const clave = 'mascota-visible';

  @override
  bool build() => ref.watch(sharedPreferencesProvider).getBool(clave) ?? true;

  Future<void> cambiar(bool valor) async {
    state = valor;
    await ref.read(sharedPreferencesProvider).setBool(clave, valor);
  }
}

final mostrarMascotaProvider = NotifierProvider<MostrarMascotaController, bool>(
  MostrarMascotaController.new,
);
