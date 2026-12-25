#!/usr/bin/env python3
"""着せかえのデザインに使う字体から、要る字だけを取り出して Parts に置く。

usage: make_fonts.py <元の字体のフォルダ> [作るファイル…]

元の字体は、どれも SIL Open Font License 1.1。Google Fonts (https://fonts.google.com) から受け取ったもの。
取り出すのは、常用漢字と JIS 第一水準の漢字、かな、英数字、記号。それ以外の字は、iPad の字体で出る。
要るもの: pip install fonttools
"""
import os
import sys

from fontTools import subset
from fontTools.ttLib import TTFont

PARTS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Parts")
# 出すファイルと、元の字体
FONTS = {
    "font-note.ttf": "KleeOne-600", "font-board.ttf": "YuseiMagic-400", "font-station.ttf": "ZenKakuGothicNew-900", "font-dots.ttf": "DotGothic16-400",
    "font-stars.ttf": "ZenAntique-400", "font-tape.ttf": "DelaGothicOne-400", "font-pop.ttf": "MochiyPopOne-400", "font-ink.ttf": "YujiSyuku-400",
}
# 常用漢字のうち、JIS 第一水準にないもの
MORE = "亀璧餅彙怨惧憬拉摯曖楷毀沃潰瑠璃畏瞳窟箋籠羞肪腺臆艶蔑藍虞訃詣諧貪賂踪辣遜醒釜隙須頓骸鬱麓剥塡頰喩嗅嘲宛弄恣慄憚戴捗昧椎氾瘍眉稽綻緻罵腫臼舷苛諦蹴鍵韓餌駒麺乞傲冶凄刹勾哺唄埼堆妖妬娯嫉尻岡崖嵐巾弥彦戚挨拭拳挫捉旦旺枕柵桁梗梨棟汎沙洩淫湧湿煎煮熊爪爽玩瓦畿痕痩眺睦睨祉禍秩窮箸籍粘紡綺翁肘股脇脊膝膳芯茨葛蓋藤蜂蜜袖裾詮誰謎貌貼賭踊遡遮那酎醤釣鉢錦錮鍋鎌闇阪隅韻頃頬顎飴駄鶴鹿鷹黛"


def letters():
    found = set(chr(code) for code in range(0x20, 0x7F)) | set("×÷±°·…‥—–‘’“”•′″‰€¥→←↑↓⇒⇔∞∴♪★☆○●◎◇◆□■△▲▽▼※〒♯♭†‡§¶〜") | set(MORE)
    for row in range(1, 48):
        if 9 <= row <= 15:
            continue
        for cell in range(1, 95):
            try:
                found.add(bytes([row + 0xA0, cell + 0xA0]).decode("euc_jp"))
            except UnicodeDecodeError:
                pass
    return found


def main(source, wanted):
    notices = []
    for target, name in FONTS.items():
        if wanted and target not in wanted:
            continue
        options = subset.Options()
        options.layout_features = ["kern", "vert"]
        options.hinting = False
        options.name_IDs = [0, 1, 2, 3, 4, 5, 6, 7, 13, 14]
        options.notdef_outline = True
        options.glyph_names = False
        options.drop_tables += ["DSIG", "GPOS", "BASE", "VORG", "gasp"]
        font = subset.load_font(os.path.join(source, name + ".ttf"), options)
        notices.append(font["name"].getDebugName(0))
        worker = subset.Subsetter(options)
        worker.populate(unicodes=[ord(letter) for letter in letters()])
        worker.subset(font)
        place = os.path.join(PARTS, target)
        subset.save_font(font, place, options)
        done = TTFont(place)
        print(f"{target:18} {done['name'].getDebugName(6):26} {done['maxp'].numGlyphs:5} 字 {os.path.getsize(place) / 1e6:.2f} MB")
    print("\n".join(sorted(set(notices))))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2:]) if len(sys.argv) >= 2 else sys.exit(__doc__)
