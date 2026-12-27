/// The app's own tagger over the committed copy of the ingredient registry, as
/// `ImportRegistrations` hands it to the page-line reading.
library;

import 'package:butlery/services/import/page_lines/left_out_food.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../../import_gate/tag_gate.dart';

Future<({AllergenReader allergensOf, TaggingService tagger})>
registryAllergens() async {
  final tagger = (await buildTagger()).tagger;
  return (allergensOf: allergensThrough(tagger.readTags), tagger: tagger);
}
