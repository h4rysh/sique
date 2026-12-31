import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:sique/domain/algorithms/goal_eta_calculator.dart';
import 'package:sique/domain/models/oil_modifier_display.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/domain/validation/domain_validator.dart';
import 'package:sique/presentation/screens/onboarding/steps/onboarding_step_scaffold.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/sique_bouncy.dart';
import 'package:sique/presentation/widgets/sique_sheet_helper.dart';
import 'package:sique/presentation/widgets/sique_weight_ruler.dart';
import 'package:sique/presentation/widgets/strategy/strategy_preferences_sheet.dart';
import 'package:sique/utils/unit_formatter.dart';

part 'step_profile_basics.dart';
part 'step_body_metrics.dart';
part 'step_target_pace.dart';
part 'step_lifestyle_nutrition.dart';
