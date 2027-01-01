#!/usr/bin/env python3
"""Pregătește fonturile aplicației; se rulează din nou după ce se schimbă traducerile în chineză sau japoneză.

Limbile cu litere latine: Inter, tăiat la literele europene. Textul obișnuit și titlurile mari au desene ușor diferite
(axa `opsz`), ca fontul iPhone-ului: la mărimi mari, literele stau mai strâns.

Chineză și japoneză: fonturile întregi au 10-18 MB; în aplicație intră doar caracterele folosite în `assets/l10n`
și în datele calendaristice. `test/language_test.dart` spune când lipsește un caracter.

Arabă: literele vin din Noto Sans Arabic, iar literele latine, cifrele și semnele din fontul aplicației. În PDF,
un rând din două fonturi s-ar rupe literă cu literă și s-ar amesteca ordinea cuvintelor.

Din folderul `Aplicatie_Mobile`:

    pip install fonttools
    python3 tool/subset_fonts.py <folder cu InterVariable.ttf, NotoSansSC.ttf, NotoSansJP.ttf și NotoSansArabic.ttf>

Fonturile întregi (licența OFL): Inter 4 din https://github.com/rsms/inter, celelalte din
https://github.com/google/fonts, `ofl/notosanssc`, `ofl/notosansjp` și `ofl/notosansarabic` (varianta cu grosime
reglabilă, redenumită fără paranteza din nume).
"""
import json
import string
import sys
import tempfile
from pathlib import Path

from fontTools import merge, subset
from fontTools.ttLib import TTFont
from fontTools.ttLib.scaleUpem import scale_upem
from fontTools.varLib import instancer

SOURCES = Path(sys.argv[1])
FONTS = Path('assets/fonts')
SCRIPTS = FONTS / 'scripts'
FEATURES = ('kern', 'liga', 'calt', 'ccmp', 'locl', 'mark', 'mkmk', 'case', 'tnum')

# Literele europene, cu diacriticele românești și maghiare, și semnele de care are nevoie interfața.
LATIN = [
    *range(0x20, 0x7F), *range(0xA0, 0x180), 0x192, *range(0x218, 0x21C), 0x237, *range(0x2C6, 0x2DE), *range(0x300, 0x30D),
    0x326, 0x327, 0x328, 0x394, 0x3A9, 0x3BC, 0x3C0, *range(0x1E80, 0x1E86), 0x1E9E, 0x1EF2, 0x1EF3, 0x2007, 0x2009, 0x200A, 0x200B,
    *range(0x2010, 0x2015), *range(0x2018, 0x201F), *range(0x2020, 0x2023), 0x2026, 0x202F, 0x2030, 0x2032, 0x2033, 0x2039, 0x203A,
    0x2044, *range(0x2080, 0x208A), 0x20AC, 0x20B9, 0x2113, 0x2122, 0x212E, *range(0x2190, 0x219A), 0x2202, 0x2206, 0x220F, 0x2211,
    0x2212, 0x221A, 0x221E, 0x222B, 0x2248, 0x2260, 0x2264, 0x2265, 0x25CA, 0x25CF, 0x2713, 0x2717,
]

KANA = ''.join(map(chr, [*range(0x3041, 0x3097), *range(0x30A1, 0x30FD)]))
DATES = {
    'zh': '年月日周星期一二三四五六七八九十上下午时分秒',
    'ja': '年月日週曜火水木金土一二三四五六七八九十午前後時分秒' + KANA,
}
# Literele arabe, semnele lor și formele legate, de care are nevoie PDF-ul.
ARABIC = [
    *range(0x0600, 0x0700), *range(0x0750, 0x0780), *range(0x08A0, 0x0900),
    *range(0xFB50, 0xFE00), *range(0xFE70, 0xFF00), *range(0x200C, 0x2010), 0x25CC,
]


def cut(font, features=('*',), **characters):
    subsetter = subset.Subsetter(subset.Options(layout_features=list(features), name_IDs=['*'], notdef_outline=True))
    subsetter.populate(**characters)
    subsetter.subset(font)
    return font


def load(path):
    # Fără data de azi în fișier: aceleași surse dau același font.
    return TTFont(path, recalcTimestamp=False)


def save(font, name, folder=SCRIPTS):
    target = folder / f'{name}.ttf'
    font.recalcTimestamp = False
    font.save(target)
    print(f'{target}: {len(TTFont(target).getBestCmap())} caractere, {target.stat().st_size // 1024} KB')


for family, size, weights in (
    ('Inter', 18, {'Regular': 400, 'Medium': 500, 'SemiBold': 600, 'Bold': 700}),
    ('InterDisplay', 32, {'SemiBold': 600, 'Bold': 700}),
):
    for style, weight in weights.items():
        font = instancer.instantiateVariableFont(load(SOURCES / 'InterVariable.ttf'), {'opsz': size, 'wght': weight})
        for record in font['name'].names:
            if record.nameID in (1, 3, 4, 6, 16):
                record.string = f'{family}-{style}' if record.nameID in (3, 6) else f'{family} {style}'
        font['OS/2'].usWeightClass = weight
        # Fără desenele alternative ale literelor: ar tripla fișierul.
        save(cut(font, features=FEATURES, unicodes=LATIN), f'{family}-{style}', FONTS)

for language, name in (('zh', 'NotoSansSC'), ('ja', 'NotoSansJP')):
    texts = json.loads(Path(f'assets/l10n/{language}.json').read_text(encoding='utf-8')).values()
    # 500: puțin mai gros decât textul obișnuit, ca semnele să se citească ușor.
    font = instancer.instantiateVariableFont(load(SOURCES / f'{name}.ttf'), {'wght': 500}, updateFontNames=True)
    save(cut(font, text=''.join(texts) + DATES[language] + string.printable.strip() + '　、。，：；！？（）「」“”…—·・'), name)

for name, weight, latin in (('NotoSansArabic', 500, 'Regular'), ('NotoSansArabic-Bold', 700, 'Bold')):
    arabic = instancer.instantiateVariableFont(load(SOURCES / 'NotoSansArabic.ttf'), {'wght': weight, 'wdth': 100})
    latin = load(FONTS / f'Inter-{latin}.ttf')
    scale_upem(latin, arabic['head'].unitsPerEm)
    credits = [f['name'].getDebugName(0) for f in (arabic, latin)]
    with tempfile.TemporaryDirectory() as folder:
        parts = [Path(folder) / 'arabic.ttf', Path(folder) / 'latin.ttf']
        cut(arabic, unicodes=ARABIC).save(parts[0])
        cut(latin, unicodes=list(latin.getBestCmap())).save(parts[1])
        options = merge.Options(drop_tables=['STAT', 'gasp', 'prep', 'fpgm', 'cvt '])
        font = merge.Merger(options=options).merge([str(p) for p in parts])
    font['head'].created, font['head'].modified = arabic['head'].created, arabic['head'].modified
    for record in font['name'].names:
        if record.nameID == 0:
            record.string = ' · '.join(credits)
        elif record.nameID in (1, 3, 4, 6, 16):
            record.string = f'{name}-SmartGlove' if record.nameID in (3, 6) else 'Noto Sans Arabic Smart Glove'
    # Noto lasă loc pentru semne puse unul peste altul, care nu apar aici: rândurile ar sta prea depărtate.
    font['hhea'].ascent = font['OS/2'].sTypoAscender = font['OS/2'].usWinAscent = 1120
    font['hhea'].descent = font['OS/2'].sTypoDescender = -480
    font['OS/2'].usWinDescent = 480
    save(font, name)
