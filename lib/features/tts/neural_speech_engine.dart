import 'dart:async';
import 'dart:io';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/contracts/speech_engine.dart';
import '../../core/utils/persian_text.dart';
import '../../core/utils/text_chunker.dart';
import 'dastresa_audio_handler.dart';
import 'gradio_tts_client.dart';
import 'tts_cache.dart' show TtsException, TtsExceptionKind;

/// Reads text aloud with the private neural voice, preloading the next chunk
/// while the current one plays. Falls back to the offline OS voice whenever
/// the network, credentials, or server fail, and supports speed control,
/// chunk skipping, and word-level progress on device TTS.
class NeuralSpeechEngine implements SpeechEngine {
  NeuralSpeechEngine({
    required GradioTtsClient client,
    DastresaAudioHandler? audioHandler,
  })  : _client = client,
        _audioHandler = audioHandler,
        _player = audioHandler?.player ?? AudioPlayer() {
    _audioHandler?.attachCallbacks(
      onPlay: resume,
      onPause: pause,
      onStop: stop,
    );
    _player.processingStateStream.listen((processingState) {
      if (processingState == ProcessingState.completed) {
        _finishChunk();
      }
    });
    _player.playbackEventStream.listen(
      (_) {},
      onError: (Object error, StackTrace stack) {
        final completer = _chunkDone;
        if (completer != null && !completer.isCompleted) {
          completer.completeError(error, stack);
        }
      },
    );
  }

  final GradioTtsClient _client;
  final DastresaAudioHandler? _audioHandler;
  final AudioPlayer _player;
  final FlutterTts _deviceTts = FlutterTts();
  final StreamController<SpeechState> _states =
      StreamController<SpeechState>.broadcast();

  SpeechState _state = const SpeechState();
  int _runId = 0;
  Completer<void>? _chunkDone;
  bool _deviceTtsReady = false;
  SpeechSource _source = SpeechSource.neural;

  double _rate = 1.0;
  List<TtsChunk> _chunks = const [];
  int _currentChunkIndex = 0;
  SpeechSource _lastPreferred = SpeechSource.neural;
  bool _lastPrefetch = true;
  String? _lastTitle;
  String? _lastSubtitle;

  /// Device-TTS progress and pause/resume offsets inside the active chunk.
  bool _devicePaused = false;
  int _deviceSubOffset = 0;
  int _deviceProgressInUtterance = 0;

  @override
  SpeechState get state => _state;

  @override
  Stream<SpeechState> get states => _states.stream;

  void _emit(SpeechState next) {
    _state = next;
    _audioHandler?.syncSpeechState(next);
    if (!_states.isClosed) _states.add(next);
  }

  void _finishChunk() {
    final completer = _chunkDone;
    if (completer != null && !completer.isCompleted) completer.complete();
  }

  double _deviceRateForLogical(double rate) =>
      (0.45 * rate).clamp(0.25, 0.85).toDouble();

  @override
  Future<void> speak(
    String text, {
    SpeechSource preferred = SpeechSource.neural,
    bool prefetch = true,
    String? title,
    String? subtitle,
    int startChunkIndex = 0,
    double? rate,
  }) async {
    await stop();
    if (rate != null) {
      _rate = rate.clamp(0.75, 1.50).toDouble();
    }
    if (title != null && title.isNotEmpty) {
      _audioHandler?.updateNowPlaying(title: title, subtitle: subtitle);
    }
    final normalized = normalizeForSpeech(text);
    if (normalized.isEmpty) return;

    final chunks = chunkText(normalized);
    if (chunks.isEmpty) return;

    _chunks = chunks;
    _lastPreferred = preferred;
    _lastPrefetch = prefetch;
    _lastTitle = title;
    _lastSubtitle = subtitle;

    final startIndex = startChunkIndex.clamp(0, chunks.length - 1);
    final runId = ++_runId;
    await _speakChunksFrom(startIndex, runId);
  }

  Future<void> _speakChunksFrom(int startIndex, int runId) async {
    final chunks = _chunks;
    if (chunks.isEmpty || startIndex < 0 || startIndex >= chunks.length) {
      return;
    }
    _currentChunkIndex = startIndex;
    _devicePaused = false;
    _deviceSubOffset = 0;
    _deviceProgressInUtterance = 0;

    _emit(
      SpeechState(
        isPreparing: true,
        source: _lastPreferred,
        activeChunk: chunks[startIndex],
        chunkIndex: startIndex,
        totalChunks: chunks.length,
        rate: _rate,
      ),
    );

    if (_lastPreferred == SpeechSource.device || !await _client.isConfigured()) {
      await _speakChunksWithDevice(
        startIndex,
        runId,
        notice: _lastPreferred == SpeechSource.neural
            ? 'reader_tts_unconfigured'
            : null,
      );
      return;
    }

    File? current;
    try {
      current = await _client.synthesizeToFile(chunks[startIndex].text);
    } on TtsException catch (error) {
      if (runId != _runId) return;
      await _speakChunksWithDevice(
        startIndex,
        runId,
        notice: error.kind == TtsExceptionKind.notConfigured
            ? 'reader_tts_unconfigured'
            : 'reader_tts_fallback',
      );
      return;
    }

    if (runId != _runId) return;

    for (var index = startIndex; index < chunks.length; index++) {
      if (runId != _runId) return;
      if (current == null) break;

      final chunk = chunks[index];
      _currentChunkIndex = index;
      _source = SpeechSource.neural;
      _emit(
        SpeechState(
          isPlaying: true,
          source: SpeechSource.neural,
          activeChunk: chunk,
          chunkIndex: index,
          totalChunks: chunks.length,
          rate: _rate,
        ),
      );

      Future<File?>? prefetched;
      if (_lastPrefetch && index + 1 < chunks.length) {
        prefetched = _prefetch(chunks[index + 1]);
      }

      try {
        await _playFile(current, runId);
      } catch (_) {
        if (runId != _runId) return;
        await _speakChunksWithDevice(
          index,
          runId,
          notice: 'reader_tts_fallback',
        );
        return;
      }

      if (runId != _runId) return;
      if (index + 1 >= chunks.length) break;

      File? next = prefetched == null ? null : await prefetched;
      if (runId != _runId) return;

      if (next == null) {
        try {
          next = await _client.synthesizeToFile(chunks[index + 1].text);
        } on TtsException {
          if (runId != _runId) return;
          await _speakChunksWithDevice(
            index + 1,
            runId,
            notice: 'reader_tts_fallback',
          );
          return;
        }
      }
      current = next;
    }

    if (runId != _runId) return;
    _chunks = const [];
    _emit(SpeechState(rate: _rate));
  }

  Future<File?> _prefetch(TtsChunk chunk) async {
    try {
      return await _client.synthesizeToFile(chunk.text);
    } catch (_) {
      return null;
    }
  }

  Future<void> _playFile(File file, int runId) async {
    final done = Completer<void>();
    _chunkDone = done;
    try {
      await _player.setFilePath(file.path);
      await _player.setSpeed(_rate);
      if (runId != _runId) {
        await _player.stop();
        return;
      }
      unawaited(_player.play());
      await done.future;
    } finally {
      if (identical(_chunkDone, done)) _chunkDone = null;
    }
  }

  Future<void> _configureDeviceTts(int activeRunId) async {
    if (!_deviceTtsReady) {
      try {
        await _deviceTts.setLanguage('fa-IR');
      } catch (_) {
        await _deviceTts.setLanguage('fa');
      }
      try {
        await _deviceTts.awaitSpeakCompletion(true);
        await _deviceTts.setPitch(1.0);
        await _deviceTts.setVolume(1.0);
        _deviceTts.setProgressHandler((text, start, end, word) {
          if (_runId == 0 || _chunks.isEmpty || _devicePaused) return;
          if (_currentChunkIndex < 0 || _currentChunkIndex >= _chunks.length) {
            return;
          }
          _deviceProgressInUtterance = start;
          final chunk = _chunks[_currentChunkIndex];
          final wordStart = (chunk.start + _deviceSubOffset + start)
              .clamp(chunk.start, chunk.end);
          final wordEnd = (chunk.start + _deviceSubOffset + end)
              .clamp(wordStart, chunk.end);
          if (_state.activeWordStart == wordStart &&
              _state.activeWordEnd == wordEnd) {
            return;
          }
          _emit(
            _state.copyWith(
              activeWordStart: wordStart,
              activeWordEnd: wordEnd,
            ),
          );
        });
      } catch (_) {
        // Some platforms do not support every setting; speaking may still work.
      }
      _deviceTtsReady = true;
    }
    try {
      if (activeRunId == _runId) {
        await _deviceTts.setSpeechRate(_deviceRateForLogical(_rate));
      }
    } catch (_) {}
  }

  Future<void> _speakChunksWithDevice(
    int startIndex,
    int runId, {
    String? notice,
    int initialSubOffset = 0,
  }) async {
    final chunks = _chunks;
    if (chunks.isEmpty || startIndex >= chunks.length) return;
    _source = SpeechSource.device;
    var firstNotice = notice;

    for (var index = startIndex; index < chunks.length; index++) {
      if (runId != _runId) return;
      final chunk = chunks[index];
      _currentChunkIndex = index;
      _devicePaused = false;
      final subOffset = index == startIndex
          ? initialSubOffset.clamp(0, mathMaxZero(chunk.text.length - 1))
          : 0;
      _deviceSubOffset = subOffset;
      _deviceProgressInUtterance = 0;

      final utterText =
          subOffset == 0 ? chunk.text : chunk.text.substring(subOffset).trim();
      if (utterText.isEmpty) continue;

      _emit(
        SpeechState(
          isPreparing: true,
          source: SpeechSource.device,
          activeChunk: chunk,
          chunkIndex: index,
          totalChunks: chunks.length,
          rate: _rate,
          message: firstNotice,
        ),
      );

      try {
        await _configureDeviceTts(runId);
        if (runId != _runId || _devicePaused) return;
        _emit(
          SpeechState(
            isPlaying: true,
            source: SpeechSource.device,
            activeChunk: chunk,
            chunkIndex: index,
            totalChunks: chunks.length,
            rate: _rate,
            message: firstNotice,
          ),
        );
        firstNotice = null;
        await _deviceTts.speak(utterText);
        if (runId != _runId || _devicePaused) return;
      } catch (error) {
        if (runId != _runId || _devicePaused) return;
        _chunks = const [];
        _emit(
          SpeechState(
            source: SpeechSource.device,
            rate: _rate,
            message: firstNotice,
            error: error.toString(),
          ),
        );
        return;
      }
    }

    if (runId != _runId || _devicePaused) return;
    _chunks = const [];
    _emit(SpeechState(rate: _rate));
  }

  static int mathMaxZero(int v) => v < 0 ? 0 : v;

  @override
  Future<void> setRate(double rate) async {
    final nextRate = rate.clamp(0.75, 1.50).toDouble();
    if ((nextRate - _rate).abs() < 0.005) return;
    _rate = nextRate;
    if (!_state.isBusy) {
      _emit(_state.copyWith(rate: _rate));
      return;
    }
    _emit(_state.copyWith(rate: _rate));
    if (_source == SpeechSource.neural) {
      try {
        await _player.setSpeed(_rate);
      } catch (_) {}
      return;
    }
    // Restart the active utterance smoothly so Android TextToSpeech picks up
    // the new rate immediately from the current word.
    if (_state.isPlaying && !_state.isPaused && _chunks.isNotEmpty) {
      final chunk = _chunks[_currentChunkIndex];
      final resumeAt =
          (_deviceSubOffset + _deviceProgressInUtterance).clamp(0, chunk.text.length);
      _devicePaused = true;
      try {
        await _deviceTts.stop();
      } catch (_) {}
      final runId = ++_runId;
      await _speakChunksWithDevice(
        _currentChunkIndex,
        runId,
        initialSubOffset: resumeAt,
      );
    } else {
      try {
        await _deviceTts.setSpeechRate(_deviceRateForLogical(_rate));
      } catch (_) {}
    }
  }

  @override
  Future<void> skipToChunk(int chunkIndex) async {
    if (_chunks.isEmpty) return;
    final target = chunkIndex.clamp(0, _chunks.length - 1);
    final chunks = _chunks;
    final preferred = _lastPreferred;
    final prefetch = _lastPrefetch;
    final title = _lastTitle;
    final subtitle = _lastSubtitle;
    await stop();
    if (title != null && title.isNotEmpty) {
      _audioHandler?.updateNowPlaying(title: title, subtitle: subtitle);
    }
    _chunks = chunks;
    _lastPreferred = preferred;
    _lastPrefetch = prefetch;
    _lastTitle = title;
    _lastSubtitle = subtitle;
    final runId = ++_runId;
    await _speakChunksFrom(target, runId);
  }

  @override
  Future<void> skipNext() async {
    if (_chunks.isEmpty) return;
    if (_currentChunkIndex + 1 >= _chunks.length) return;
    await skipToChunk(_currentChunkIndex + 1);
  }

  @override
  Future<void> skipPrevious() async {
    if (_chunks.isEmpty) return;
    final target = _currentChunkIndex > 0 ? _currentChunkIndex - 1 : 0;
    await skipToChunk(target);
  }

  @override
  Future<void> pause() async {
    if (!_state.isPlaying || _state.isPaused) return;
    if (_source == SpeechSource.device) {
      _devicePaused = true;
    }
    try {
      if (_source == SpeechSource.neural) {
        await _player.pause();
      } else {
        await _deviceTts.stop();
      }
    } catch (_) {
      // Pausing is best-effort; playback can still be stopped.
    }
    _emit(_state.copyWith(isPaused: true));
  }

  @override
  Future<void> resume() async {
    if (!_state.isPlaying || !_state.isPaused) return;

    if (_source == SpeechSource.neural) {
      try {
        unawaited(_player.play());
      } catch (_) {}
      _emit(_state.copyWith(isPaused: false));
      return;
    }

    if (_chunks.isEmpty) {
      _emit(_state.copyWith(isPaused: false));
      return;
    }
    final chunk = _chunks[_currentChunkIndex.clamp(0, _chunks.length - 1)];
    final offset =
        (_deviceSubOffset + _deviceProgressInUtterance).clamp(0, chunk.text.length);
    final runId = ++_runId;
    await _speakChunksWithDevice(
      _currentChunkIndex,
      runId,
      initialSubOffset: offset,
    );
  }

  @override
  Future<void> stop() async {
    _runId++;
    _devicePaused = false;
    _chunks = const [];
    _currentChunkIndex = 0;
    _deviceSubOffset = 0;
    _deviceProgressInUtterance = 0;
    _finishChunk();
    try {
      await _player.stop();
    } catch (_) {}
    try {
      await _deviceTts.stop();
    } catch (_) {}
    if (_state.isBusy || _state.isPaused || _state.activeChunk != null) {
      _emit(SpeechState(rate: _rate));
    }
  }

  @override
  Future<void> dispose() async {
    _runId++;
    await _player.dispose();
    await _states.close();
  }
}
