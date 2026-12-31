#!/usr/bin/env python3
"""Taie din nou fonturile pentru chineză și japoneză, după ce se schimbă traducerile.

Fonturile întregi au 10-18 MB; în aplicație intră doar caracterele folosite în `assets/l10n` și în datele
calendaristice. `test/language_test.dart` spune când lipsește un caracter. Din folderul `Aplicatie_Mobile`:

    pip install fonttools
    python3 tool/subset_fonts.py <folder cu NotoSansSC.ttf și NotoSansJP.ttf>

Fonturile întregi (licența OFL) sunt în https://github.com/google/fonts, `ofl/notosanssc` și `ofl/notosansjp`
(varianta cu grosime reglabilă, redenumită fără „[wght]”).
"""
import json
import string
import sys
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

KANA = ''.join(map(chr, [*range(0x3041, 0x3097), *range(0x30A1, 0x30FD)]))
DATES = {
    'zh': '年月日周星期一二三四五六七八九十上下午时分秒',
    'ja': '年月日週曜火水木金土一二三四五六七八九十午前後時分秒' + KANA,
}

for language, name in (('zh', 'NotoSansSC'), ('ja', 'NotoSansJP')):
    texts = json.loads(Path(f'assets/l10n/{language}.json').read_text(encoding='utf-8')).values()
    font = TTFont(Path(sys.argv[1]) / f'{name}.ttf')
    # 500: puțin mai gros decât textul obișnuit, ca semnele să se citească ușor.
    font = instancer.instantiateVariableFont(font, {'wght': 500}, updateFontNames=True)
    cut = subset.Subsetter(subset.Options(layout_features=['*'], name_IDs=['*'], notdef_outline=True))
    cut.populate(text=''.join(texts) + DATES[language] + string.printable.strip() + '　、。，：；！？（）「」“”…—·・')
    cut.subset(font)
    target = Path(f'assets/fonts/scripts/{name}.ttf')
    font.save(target)
    print(f'{target}: {len(font.getBestCmap())} caractere, {target.stat().st_size // 1024} KB')
