# Review notes

## Part 1: catalogue (catalog-text.json, 402 keys, all four languages)

Identical to English: `item.vape` (mi, "Vape": loanword in NZ usage). Brand and scheme names kept in English: MfE, Packaging Forum, saveBOARD, Bin Day NZ, SIM, LPG, USB, eftpos, Pyrex-type brand words (pairekes in mi search words), iphone, ipad, lego, kleenex, tetra pak. Plastic codes, sizes (100 x 140 mm, 50 mm, 4 litres, 10 x 14 cm, 5 cm) and numbers kept as digits. "Notice No. 2" in source.s2 keeps the number 2.

### te reo Māori (least sure; a fluent speaker should check these first)
All search.* lines in mi are my best attempt and many words in them are loanwords or guesses; a wrong word there only costs a search hit, but check the item names too.
- `item.pump-top` "Pane papu", `rule.pumps` "papu", "pana": no settled word for a soap pump or trigger; "pana" (push/propel) for trigger is a guess. Also `item.trigger-spray` "Rehu pana".
- `item.citrus-peel` "Hiako huarākau ārani": no everyday word for "citrus"; this names oranges only. Better word wanted.
- `rule.e-waste`, `question.plug`: "mono hiko" for "plug" is a guess (electrical plug). The sentence "Ko ngā mea katoa he pākahiko, he mono hiko rānei tōna, he para hiko" may read stiffly.
- `item.toaster` "Kaitōhi taro", `item.remote-control` "Whakahaere mamao", `item.torch` "Rama pūoro", `item.kettle` "Kētera", `item.hair-dryer`: appliance names are not standard; check against current usage.
- `rule.sanitary`, `do.sanitary`, `item.sanitary-products` "ngā hua hauora wahine": descriptive phrase, not an established term.
- Grease stains: "tohu hinu" (greasy marks); a fluent speaker may prefer another word.
- `do.cardboard`/`rule.cardboard` "kātene" is used for cardboard AND for cartons (the app already does this: "Pepa me ngā kātene"). Cartons are "kātene" and a liquid carton is "pepa kātene wai"; there is some ambiguity.
- `item.plastic-bag`/`dropoff.*`: "wāhi tuku" for "drop-off" and "tuku whakahoki" for "take-back" are new coinages for this feature; check they read naturally.
- Macrons: re-check every word with a long vowel; I have no dictionary here.

### Simplified Chinese
- `dropoff.*` "回收点" for "drop-off" (a place to leave things); fine, but "takes back" shops use 回收 too.
- `rule.pumps`, `item.pump-top`, `item.trigger-spray`: "泵头", "扳机喷头" are descriptive; check the everyday name.
- `item.aa-battery` search words use 5号/7号 for AA/AAA, which is the Chinese convention (digits intentionally differ from English).
- `rule.lids` "系带盖子" (tethered lid): everyday word may be "连体盖".
- `item.food-tin` "钢制食品罐" and `item.drink-can` use 罐; the app already uses "锡罐、钢罐和铝罐".

### Korean
- `dropoff.*` "수거함" (collection box) for drop-off: it implies a bin; "배출 장소" is the alternative.
- `item.apple-core` "사과 속", `item.button-battery` "단추 건전지" (colloquially 동전/코인/버튼 건전지).
- `rule.lids` "몸체에 붙어 있는 뚜껑" for tethered lids.
- `item.ovenware` "깨진 오븐용 그릇".
- Council is "의회" as in the app (the app also uses 지자체 once for the word "Council").

### Hindi
- `item.apple-core` "सेब का गूदा-बीज (कोर)": no neat word; check.
- `item.citrus-peel` "नींबू-संतरे का छिलका": lists the two commonest citrus fruits.
- "जमा-स्थान" for drop-off and "टेक-बैक" for take-back: new terms for this feature; "संग्रह" is kept for collection as in the app, but "संग्रह" for a drop-off would be confusing, so avoided.
- "नैपी" for nappy; many Hindi speakers say "डायपर" (included in search words).
- `rule.garden-branches`: "बड़ी शाखाओं के लिए हर काउंसिल के अपने नियम हैं" slightly expands "up to each council".
- Glass: the app mixes "काँच" and "कांच"; I used "काँच".

### Ambiguous English
- `part.pot` ("Pot", a yoghurt-type pot) and `part.tub`: translated as small cup (杯/ipu iti/용기/कप) vs tub (桶/ipu nui/통/टब); confirm they are not meant for plant pots.
- `rule.fallback-garden` "Rubbish does not take garden waste": translated literally (the rubbish bin does not take garden waste).
- `rule.garden-branches` "up to each council": translated as decided by each council.
- `rule.elim-crockery` "no other bin takes them": translated as stated.
- `search.*` keys: the engine splits on , ， 、 so the zh lists use ，; mi/ko/hi use commas. Non-English search words are synonyms, not literal translations.

## Round 2 (83 keys added or redone; `parts/p6.txt`)
Removed: `question.tethered`, `do.bottle-tethered`. Redone: `do.bottle-cap`, `do.polystyrene-pack`, `rule.polystyrene-pack`.

### te reo Māori (least sure)
- 36 unruled objects: many names are descriptive or loanwords (bruha, spatula, foundation, mascara, thermos, keep cup, wok). Check: `item.sponge` "Taipoipoi", `item.wet-wipes` "Kāpura mākū", `item.dishcloth` "Lāpa horoi rīhi", `item.soap-bar` "Poro hopi", `item.perfume-bottle` "Pātara hinu kakara", `item.razor` "Heu", `item.umbrella` "Maru", `item.wallet` "Peke moni", `item.pen`, `item.garden-hose` "Ngongo wai māra", `item.coat-hanger` "Hanga kākahu", `item.picture-frame`, `item.sunglasses` "Mataaho rā, mataaho rānei", `item.metal-cutlery`, `item.large-appliance`.
- `group.norule` "Kāore anō kia whai ture whaimana", `source.no-rule` (Whiringa-ā-rangi = November), `rule.norule`.
- search.* words for the new group are partly guesses; whiteware, keep cup, bento, nespresso kept in English.
### Simplified Chinese
- `item.pots-pans` is "锅" (covers pot and pan; search words list both). `item.cd-dvd` "光盘（CD或DVD）".
### Korean
- `item.coffee-pod` "커피 캡슐"; `item.reusable-cup` "재사용 컵" (many say 텀블러, in search words); `item.metal-bottle` "금속 물병".
### Hindi
- `item.pots-pans` "पतीला या कड़ाही"; `item.soap-bar` "साबुन की टिकिया"; `item.wallet` "बटुआ" (search has पर्स); `item.keep cup` kept as "कीप कप" in search only.
### Ambiguous English
- `do.bottle-cap`: "A cap that stays attached can stay on, open" translated as a cap that stays attached may stay on the bottle, left open.
- `item.plant-soil` is "Soil" (potting soil/earth); translated as plain soil.

## te reo Māori clean-up pass (all four categories re-read)
Removed invented or garbled words (lāpa, bruha, kapsule, hoda, pairekes, kolone, jandalste, matiti for chips, papu, kāpura, tāmeini, haita, pūtēne, ahuahu, tiini, pūtohe, oparauau and others); English search terms are now spelled as English (soda, capsule, pyrex, cologne, brush, hanger, jandals, jeans, cider, champagne, butane).
Displayed names changed: pizza box now "parehe"; cereal box "Pouaka kai parakuihi"; yoghurt pot "Ipu hua miraka" (descriptive, no established word known to me); vape "Hikareti hiko" (descriptive); dishcloth "Kākahu horoi rīhi"; sponge "Mea horoi rīhi"; chip packet "Pēke rīwai parai"; tissues "Pepa muku"; wet wipes "Pepa muku mākū"; coat hanger "Mea tārewa kākahu"; pump top "Pane pēhi"; broken ovenware "Ipu tunu pakaru".
Still needs a fluent speaker: all the descriptive names above; "polystyrene" kept as the material name (the app already does); "pepa tākai" (serviette); "mataaho" (glasses); "mono hiko" (plug); "mowhiti kī" (key ring); "rama pūoro" (torch); "tae ngutu" (lipstick); "pene tohu".

## Part 2: interface strings (51 keys, added via add-strings.py; camera permission in four InfoPlist.strings)
Tab name "Sort" is "分类" / "Whakarōpū" / "분류" / "छाँटें"; "Last sorted" and sentences that mention Sort use the same word. Check:
### te reo Māori
- "Whakarōpū" (to classify) as the tab name; "Whakarōpū whakamutunga" for Last sorted. No better established word known to me.
- "Whakakāhia / Whakawetohia te rama" for torch on/off (torch rendered plainly as "light").
- "ripa" for "tab" (transliteration; check), "porowhita tirotiro" for Viewfinder (descriptive), "Ngā mihi" for Acknowledgements, "Ka rerekē" for "It depends", "Ō ipu" for "Your bins", "Aratohu ipu" for Bin guide, "Tauira" for model.
- Camera permission text (InfoPlist): "Ka whakamahia e Bin Day NZ te kāmera hei tautuhi i tētahi mea, ā, hei kī i tōna ipu."
### Simplified Chinese
- "No bin" is "无对应桶" (a little longer than English); "Acknowledgements" "致谢"; "抠图" not used (用“小幅抠图” in the cut-out sentence; check wording).
### Korean
- "Bin guide" is "분리배출 안내" (a natural phrase but narrower than "bin guide"); "Your bins" is "내 쓰레기통"; "cut-out picture" as "누끼 이미지" (colloquial).
### Hindi
- "छाँटें" as the tab name (imperative, "Sort"); "आभार" for Acknowledgements; "इस डिब्बे में डालने के लिए" etc. are long for VoiceOver hints but fine.
