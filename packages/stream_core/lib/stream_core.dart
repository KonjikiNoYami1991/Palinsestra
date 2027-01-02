// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Streams and recordings shared by app and server: relay with safe failover,
/// outgoing playlist and guide, recorder to file.
library;

export 'src/aes_cbc.dart';
export 'src/alerts.dart';
export 'src/apple_streams.dart';
export 'src/auto_recorder.dart';
export 'src/dash.dart';
export 'src/dash_reader.dart';
export 'src/drm_gateway.dart';
export 'src/drm_license.dart';
export 'src/drm_relay.dart';
export 'src/free_space.dart';
export 'src/hlg.dart';
export 'src/hls.dart';
export 'src/mp4_merger.dart' show Mp4Merger, isProtectedInit;
export 'src/outputs.dart';
export 'src/recorder.dart';
export 'src/recording_health.dart';
export 'src/stream_hub.dart';
export 'src/track_merger.dart';
export 'src/ts_merger.dart';
