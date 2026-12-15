import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../data/models/reciter_model.dart';

part 'quran_readers_state.dart';

enum QuranReciterFilter { wordByWord, verseOnly, surah }

class QuranReadersCubit extends Cubit<QuranReadersState> {
  QuranReadersCubit() : super(QuranReadersInitial()) {
    ReciterAudioHelper.loadCachedReciters();
    reciters = List.from(ReciterAudioHelper.availableReciters);
    ReciterAudioHelper.availableRecitersNotifier.addListener(_onCatalogChanged);
    getQuranReaders();
  }
  final searchController = TextEditingController();
  QuranReciterFilter selectedFilter = QuranReciterFilter.surah;
  List<ReciterAudioModel> reciters = [];

  /// Pure filtering logic, independent of the remote reciter source.
  static List<ReciterAudioModel> filterReciters({
    required List<ReciterAudioModel> reciters,
    required QuranReciterFilter filter,
    String query = '',
  }) {
    final normalizedQuery = query.trim().toLowerCase();
    return reciters.where((reciter) {
      final supportsFilter = switch (filter) {
        QuranReciterFilter.wordByWord => reciter.supportsMode(
          ReciterAudioMode.wordByWord,
        ),
        QuranReciterFilter.verseOnly => reciter.supportsMode(
          ReciterAudioMode.ayahByAyah,
        ),
        QuranReciterFilter.surah => reciter.supportsMode(
          ReciterAudioMode.fullSurah,
        ),
      };
      if (!supportsFilter) return false;
      if (normalizedQuery.isEmpty) return true;
      return reciter.displayName.toLowerCase().contains(normalizedQuery) ||
          reciter.name.toLowerCase().contains(normalizedQuery) ||
          reciter.style.toLowerCase().contains(normalizedQuery) ||
          reciter.category.toLowerCase().contains(normalizedQuery);
    }).toList();
  }

  void _onCatalogChanged() {
    reciters = List.from(ReciterAudioHelper.availableReciters);
    _emitFiltered();
  }

  void onSearch(String? value) {
    _emitFiltered();
  }

  void selectFilter(QuranReciterFilter filter) {
    if (selectedFilter == filter) return;
    selectedFilter = filter;
    _emitFiltered();
  }

  void _emitFiltered() {
    if (isClosed) return;
    emit(
      QuranReadersSuccess(
        reciters: filterReciters(
          reciters: reciters,
          filter: selectedFilter,
          query: searchController.text,
        ),
      ),
    );
  }

  Future<void> getQuranReaders() async {
    // Show cached/default reciters immediately; the startup refresh and
    // this call share one in-flight request, and the notifier listener
    // updates the open library when the full catalog lands.
    _onCatalogChanged();
    await ReciterAudioHelper.fetchRemoteReciters();
    if (!isClosed) _onCatalogChanged();
  }

  @override
  Future<void> close() {
    ReciterAudioHelper.availableRecitersNotifier.removeListener(
      _onCatalogChanged,
    );
    searchController.dispose();
    return super.close();
  }
}
