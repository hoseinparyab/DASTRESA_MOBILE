import '../utils/text_chunker.dart';

enum SpeechSource { neural, device }

class SpeechState {
  const SpeechState({
    this.isPlaying = false,
    this.isPaused = false,
    this.isPreparing = false,
    this.activeChunk,
    this.chunkIndex = 0,
    this.totalChunks = 0,
    this.rate = 1.0,
    this.activeWordStart,
    this.activeWordEnd,
    this.source = SpeechSource.neural,
    this.message,
    this.error,
  });

  final bool isPlaying;
  final bool isPaused;
  final bool isPreparing;
  final TtsChunk? activeChunk;
  final int chunkIndex;
  final int totalChunks;
  final double rate;

  /// Optional 0-based range inside the normalized spoken text when the
  /// underlying engine reports live word boundaries (e.g. device TTS).
  final int? activeWordStart;
  final int? activeWordEnd;

  final SpeechSource source;
  final String? message;
  final String? error;

  bool get isBusy => isPlaying || isPreparing;

  SpeechState copyWith({
    bool? isPlaying,
    bool? isPaused,
    bool? isPreparing,
    TtsChunk? activeChunk,
    bool clearChunk = false,
    int? chunkIndex,
    int? totalChunks,
    double? rate,
    int? activeWordStart,
    int? activeWordEnd,
    bool clearWord = false,
    SpeechSource? source,
    String? message,
    bool clearMessage = false,
    String? error,
    bool clearError = false,
  }) {
    return SpeechState(
      isPlaying: isPlaying ?? this.isPlaying,
      isPaused: isPaused ?? this.isPaused,
      isPreparing: isPreparing ?? this.isPreparing,
      activeChunk: clearChunk ? null : (activeChunk ?? this.activeChunk),
      chunkIndex: chunkIndex ?? this.chunkIndex,
      totalChunks: totalChunks ?? this.totalChunks,
      rate: rate ?? this.rate,
      activeWordStart: clearWord ? null : (activeWordStart ?? this.activeWordStart),
      activeWordEnd: clearWord ? null : (activeWordEnd ?? this.activeWordEnd),
      source: source ?? this.source,
      message: clearMessage ? null : (message ?? this.message),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// Domain port for read-aloud. The PDF feature only depends on this surface,
/// so the neural/offline implementations can be swapped freely.
abstract class SpeechEngine {
  Stream<SpeechState> get states;
  SpeechState get state;

  Future<void> speak(
    String text, {
    SpeechSource preferred = SpeechSource.neural,
    bool prefetch = true,
    String? title,
    String? subtitle,
    int startChunkIndex = 0,
    double? rate,
  });

  Future<void> setRate(double rate);

  Future<void> skipToChunk(int chunkIndex);

  Future<void> skipNext();

  Future<void> skipPrevious();

  Future<void> pause();

  Future<void> resume();

  Future<void> stop();

  Future<void> dispose();
}
