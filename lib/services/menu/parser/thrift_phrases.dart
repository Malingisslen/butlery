/// How people say that the whole week is to be cheap, for [readThrift].
library;

import 'package:butlery/services/menu/parser/phrase_taking.dart';

const _r = wordEnd;
const thriftDegree =
    r'(?:(?:riktigt|extra|så|ganska|hyfsat|lite|väldigt|'
    r'särskilt|speciellt|nödvändigtvis|direkt|jätte)\s+)*';
const thriftWant =
    r'(?:(?:vi|jag)\s+)?(?:(?:vill|ska|måste|behöver|försöker|försöka|'
    r'skulle|kunna|få)\s+)*';
const _weekNoun =
    '(?:vecka|veckan|matvecka|veckomeny|veckomenyn|meny|menyn|matsedel|'
    'veckomatsedel)';
const _money =
    '(?:mat|hushålls)?(?:kostnad(?:en|er|erna)?|budget(?:en)?|pengar(?:na)?|'
    'utgift(?:er|erna)?|konto(?:t)?|slantar(?:na)?)';
const _purse =
    '(?:kassan|kontot|plånboken|börsen|matkassan|matkontot|hushållskassan)';
const _dear = '(?:dyrt|dyra|dyr)(?:\\s+(?:rätter|mat|middagar|recept))?';

typedef ThriftPhrase = ({String pattern, bool saysNo, bool isCheap});

/// In order: a longer phrase before the shorter one it holds.
const List<ThriftPhrase> thriftPhrases = [
  (
    pattern:
        '(?:(?:det|de|maten)\\s+)?(?:behöver|måste|ska)\\s+inte\\s+(?:vara|va)\\s+'
        '(?:(?:för|speciellt|särskilt)\\s+)?${thriftDegree}billig[a-z]*$_r',
    saysNo: true,
    isCheap: false,
  ),
  (
    pattern:
        '(?:(?:det|de|maten)\\s+)?(?:(?:får|ska|behöver|måste)\\s+)?inte\\s+'
        '(?:(?:vara|va|kosta|bli)\\s+)?(?:(?:för|så|alltför)\\s+)?'
        '(?:$_dear$_r|mycket\\s+pengar$_r)',
    saysNo: true,
    isCheap: true,
  ),
  (
    pattern:
        '(?:inget|inge|inga|ingen)\\s+(?:(?:för|så|alltför)\\s+)?$_dear$_r',
    saysNo: true,
    isCheap: true,
  ),
  (
    pattern:
        '(?:(?:en|ett)\\s+)?(?:stor[\\s-]*spar(?:[\\s-]*(?:vecka|veckan))?|'
        '(?:spar|snål|budget|billig|lågpris)(?:vecka|veckan|meny|menyn))$_r',
    saysNo: false,
    isCheap: true,
  ),
  (
    pattern:
        '(?:(?:en|den\\s+här|hela)\\s+)?$thriftDegree(?:billigare|billig|snål|sparsam|ekonomisk|'
        'budgetvänlig|prisvärd|budget)\\s+$_weekNoun$_r',
    saysNo: false,
    isCheap: true,
  ),
  (
    pattern:
        '(?:så\\s+(?:billigt|snålt)\\s+(?:som\\s+)?(?:möjligt|det\\s+'
        '(?:bara\\s+)?går)|billigaste\\s+möjliga)$_r',
    saysNo: false,
    isCheap: true,
  ),
  (
    pattern:
        '${thriftWant}spara?\\s+(?:(?:lite|mer|in)\\s+)*(?:pengar(?:na)?|slantar|'
        'en\\s+slant|på\\s+(?:pengarna|slantarna|matkontot|matkostnaden|'
        'matbudgeten))$_r',
    saysNo: false,
    isCheap: true,
  ),
  (
    pattern:
        '(?:(?:vi|jag)\\s+)?(?:har\\s+)?(?:ont\\s+om\\s+pengar|'
        '(?:en\\s+)?(?:tajt|tight|liten|låg|stram|snäv)\\s+(?:mat)?budget)$_r',
    saysNo: false,
    isCheap: true,
  ),
  (
    pattern:
        '(?:billigt|billig|snålt)\\s+är\\s+(?:inte\\s+(?:så\\s+)?'
        '(?:viktigt|nödvändigt|ett\\s+(?:krav|måste))|inget\\s+'
        '(?:krav|måste))$_r',
    saysNo: false,
    isCheap: false,
  ),
  (
    pattern:
        '(?:billigt|snålt|dyrt)\\s+behöver\\s+(?:det|de|maten)\\s+inte\\s+'
        '(?:vara|va|bli)$_r',
    saysNo: false,
    isCheap: false,
  ),
  (
    pattern:
        '(?:(?:mat|middagar|rätter)\\s+)?(?:(?:som|det|de|maten|den)\\s+)?'
        '(?:(?:får|ska|behöver|måste)\\s+)?inte\\s+(?:'
        'kosta[rd]?(?:\\s+(?:för|så|alltför))?(?:\\s+(?:mycket|skjortan|'
        'multum|en\\s+förmögenhet))?|ruinera[r]?(?:\\s+(?:oss|mig|en))?)$_r'
        '(?:\\s+(?:den\\s+här|denna|i)\\s+veckan?$_r)?',
    saysNo: true,
    isCheap: true,
  ),
  (
    pattern:
        '$thriftWant(?:dra\\s+ner\\s+på|få\\s+ner|'
        'hålla?\\s+(?:nere|ner|i|koll\\s+på)|minska(?:\\s+på)?|sänka?|'
        'pressa)\\s+$_money$_r',
    saysNo: false,
    isCheap: true,
  ),
  (
    pattern: 'hålla?\\s+$_money\\s+(?:nere|ner)$_r',
    saysNo: false,
    isCheap: true,
  ),
  (
    pattern: 'vända?\\s+på\\s+(?:slantarna|slanten|kronorna|varje\\s+krona)$_r',
    saysNo: false,
    isCheap: true,
  ),
  (
    pattern:
        '(?:så\\s+)?lite\\s+pengar(?!\\s+över$_r)(?:\\s+som\\s+(?:möjligt|det\\s+'
        '(?:bara\\s+)?går))?$_r',
    saysNo: false,
    isCheap: true,
  ),
  (
    pattern:
        '(?:(?:det|de)\\s+(?:är|e)\\s+)?(?:lite\\s+)?(?:tight|tajt|knapert|'
        'knapp|knappt|snålt|skralt|skrala|skral|ebb|tomt|dåligt|slut|magert)\\s+(?:med|i|'
        'på|om)\\s+(?:pengar(?:na)?|$_purse)$_r',
    saysNo: false,
    isCheap: true,
  ),
  (
    pattern:
        '$_purse\\s+(?:är\\s+(?:slut|tom|tomt|skral|tunn|mager)|gråter|'
        'sinar)$_r',
    saysNo: false,
    isCheap: true,
  ),
  (
    pattern:
        '(?:(?:helt|lite|typ|ganska)\\s+)?(?:pank|panka|knaper|knapert)'
        '(?:\\s+(?:vecka|månad|period))?(?:\\s+(?:just\\s+)?nu)?$_r',
    saysNo: false,
    isCheap: true,
  ),
  (
    // "Fattiga riddare" is a dish.
    pattern:
        '(?:(?:för|en)\\s+)?(?:fattigmansvecka|fattigvecka|fattig[at]?$_r'
        '(?!\\s+riddare)(?:\\s+(?:vecka|månad|period|studenter|student))?)'
        '$_r',
    saysNo: false,
    isCheap: true,
  ),
  (
    pattern:
        '(?:(?:sista\\s+)?(?:veckan|dagarna)\\s+)?(?:innan|före)\\s+'
        'lön(?:en)?$_r',
    saysNo: false,
    isCheap: true,
  ),
  (
    pattern: '(?:sparläge(?:t)?|(?:spar|lågpris)\\s+(?:vecka|meny))$_r',
    saysNo: false,
    isCheap: true,
  ),
];
