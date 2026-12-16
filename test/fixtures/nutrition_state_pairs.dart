/// Recipe lines paired with a Livsmedelsverket food name, and whether the
/// line names a state the food is not in (BUT-2499 step 3). Food names are
/// copied from `assets/data/livsmedel_naring.json`.
const List<({String line, String food, bool conflicts})> nutritionStatePairs = [
  // Cooked words against raw, dry or uncooked foods.
  (line: '3 dl kokt ris', food: 'Ris långkornigt okokt', conflicts: true),
  (
    line: '3 dl kokt ris',
    food: 'Ris långkornigt kokt m. salt',
    conflicts: false,
  ),
  (line: '4 dl kokt pasta', food: 'Pasta okokt', conflicts: true),
  (line: '4 dl kokt pasta', food: 'Pasta kokt u. salt', conflicts: false),
  (line: '2 dl kokta kikärtor', food: 'Kikärtor torkade', conflicts: true),
  (
    line: '2 dl kokta kikärtor',
    food: 'Kikärtor torkade kokta m. salt',
    conflicts: false,
  ),
  (line: '3 dl kokta linser', food: 'Linser torkade', conflicts: true),
  (
    line: '380 g färdigkokta vita bönor',
    food: 'Vita bönor torkade',
    conflicts: true,
  ),
  (
    line: '380 g färdigkokta vita bönor',
    food: 'Vita bönor torkade kokta m. salt',
    conflicts: false,
  ),
  // Parboiled rice is sold dry.
  (line: '2 dl förkokt ris', food: 'Ris långkornigt okokt', conflicts: false),
  // A choice line: the state belongs to one of the foods only.
  (
    line: '1 kruka färsk eller 1 tsk torkad basilika',
    food: 'Basilika färsk',
    conflicts: false,
  ),
  (
    line: '2 dl crème fraiche, lätt vispad',
    food: 'Crème fraiche fett 34%',
    conflicts: false,
  ),
  (line: '300 g kokad potatis', food: 'Potatis rå', conflicts: true),
  (line: '300 g kokt makrill', food: 'Makrill rå', conflicts: true),
  (line: '300 g kokt makrill', food: 'Makrill kokt m. salt', conflicts: false),
  (line: '2 kokta ägg', food: 'Ägg rått', conflicts: true),
  (line: '2 kokta ägg', food: 'Ägg kokt', conflicts: false),
  (line: '500 g potatis', food: 'Potatis rå', conflicts: false),
  (line: '3 dl ris', food: 'Ris långkornigt okokt', conflicts: false),
  (line: 'kokvatten från pastan', food: 'Pasta okokt', conflicts: false),
  // Dried words against fresh foods.
  (line: '20 g torkad svamp', food: 'Champinjon', conflicts: true),
  (line: '1 dl torkade tranbär', food: 'Tranbär torkade', conflicts: false),
  (line: '1 msk torkad persilja', food: 'Persilja blad', conflicts: true),
  (line: '1 dl torkade aprikoser', food: 'Aprikos', conflicts: true),
  (line: '1 msk torkade tranbär', food: 'Tranbär', conflicts: true),
  (line: '1 dl torkade aprikoser', food: 'Aprikos torkad', conflicts: false),
  (
    line: '2 msk mjölkpulver, torkat',
    food: 'Mjölkpulver fett 1%',
    conflicts: false,
  ),
  (line: '3 dl torkade kikärtor', food: 'Kikärtor torkade', conflicts: false),
  (line: '200 g champinjoner', food: 'Champinjon', conflicts: false),
  // Smoked words against raw meat and fish.
  (
    line: '150 g rökt fläsk',
    food: 'Gris sidfläsk bit rå m. svål',
    conflicts: true,
  ),
  (line: '150 g rökt fläsk', food: 'Gris sidfläsk rökt', conflicts: false),
  (
    line: '200 g rökt lax',
    food: 'Lax odlad Norge fjordlax rå',
    conflicts: true,
  ),
  (line: '200 g rökt lax', food: 'Lax kallrökt', conflicts: false),
  (line: '2 rökta makrillfiléer', food: 'Makrill rå', conflicts: true),
  (
    line: '2 rökta makrillfiléer',
    food: 'Makrill filé varmrökt',
    conflicts: false,
  ),
  (line: '400 g fläsk', food: 'Gris sidfläsk bit rå m. svål', conflicts: false),
  // Light words against full-fat foods.
  (
    line: '4 dl kokosmjölk light',
    food: 'Kokosmjölk fett ca 24%',
    conflicts: true,
  ),
  (
    line: '4 dl kokosmjölk light',
    food: 'Kokosmjölk fett ca 6%',
    conflicts: false,
  ),
  (
    line: '2 dl lätt crème fraiche',
    food: 'Crème fraiche fett 34%',
    conflicts: true,
  ),
  (
    line: '2 dl lätt crème fraiche',
    food: 'Crème fraiche lätt fett 13%',
    conflicts: false,
  ),
  (line: '2 dl light grädde', food: 'Vispgrädde fett 40%', conflicts: true),
  (
    line: '3 dl lätt mjölk',
    food: 'Lättmjölk fett 0,5% berikad',
    conflicts: false,
  ),
  (line: '2 dl lättmajonnäs', food: 'Majonnäs fett 80%', conflicts: false),
  (
    line: '2 dl crème fraiche',
    food: 'Crème fraiche fett 34%',
    conflicts: false,
  ),
  (line: '1 dl light cola', food: 'Läsk cola light', conflicts: false),
  // Livsmedelsverket writes a decimal comma.
  (
    line: '3 dl lätt mellanmjölk',
    food: 'Mellanmjölk fett 1,5% berikad',
    conflicts: false,
  ),
];
