// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Rendering a [Comparison] as text: the [TableRenderer] interface, the
/// [CellStyle] of a cell, and renderers for Markdown, HTML, plain text and
/// JSON.
library;

import 'dart:convert';

import '../core/format.dart';
import '../table/table.dart';

part 'base.dart';
part 'cell_style.dart';
part 'html.dart';
part 'json.dart';
part 'markdown.dart';
part 'text.dart';
