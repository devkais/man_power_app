import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/network_providers.dart';
import '../domain/asistencia.dart';
import 'asistencias_providers.dart';

/// Historial de marcaciones del periodo elegido: la página en curso y su
/// contenido.
@immutable
class MarcacionesMesState {
  const MarcacionesMesState({required this.pagina, required this.valor});

  /// Página pedida (empieza en 1).
  final int pagina;
  final AsyncValue<PaginaMarcaciones> valor;

  /// Total de registros del periodo, una vez cargada la página.
  int? get total => valor.value?.total;
}

/// Lleva la paginación del historial mensual (30 por página). Al cambiar el
/// periodo o la sesión vuelve a la primera página, y si la página queda fuera
/// del total (p. ej. porque bajó `totalPages`) pasa a la última válida.
class MarcacionesMesViewModel extends Notifier<MarcacionesMesState> {
  int _pagina = 1;
  PeriodoAsistencia? _periodo;
  int? _sesion;

  @override
  MarcacionesMesState build() {
    final periodo = ref.watch(periodoMesActualProvider);
    final sesion = ref.watch(sesionIdProvider);
    if (periodo != _periodo || sesion != _sesion) _pagina = 1;
    _periodo = periodo;
    _sesion = sesion;

    final valor = ref.watch(
      marcacionesProvider(ConsultaMarcaciones(periodo, _pagina)),
    );
    final p = valor.value;
    if (p != null && p.totalPages > 0 && p.page > p.totalPages) {
      final ultima = p.totalPages;
      scheduleMicrotask(() {
        if (ref.mounted) irA(ultima);
      });
    }
    return MarcacionesMesState(pagina: _pagina, valor: valor);
  }

  void irA(int pagina) {
    if (pagina < 1 || pagina == _pagina) return;
    _pagina = pagina;
    ref.invalidateSelf();
  }

  /// Vuelve a la primera página (al actualizar la pantalla).
  void reiniciar() {
    _pagina = 1;
    ref.invalidateSelf();
  }

  void reintentar() => ref.invalidate(marcacionesProvider);
}

final marcacionesMesViewModelProvider =
    NotifierProvider.autoDispose<MarcacionesMesViewModel, MarcacionesMesState>(
      MarcacionesMesViewModel.new,
    );
