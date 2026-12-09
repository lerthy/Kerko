# Shtesë për punimin «Kërko | Studim fizibiliteti për shërbime fintech në Kosovë»

**Përmbajtja e kësaj shtese:** (A) etika e hulumtimit dhe e produktit, (B) verifikimi teknik i prototipit, (C) etika, drejtësia dhe përfshirja në dizajnin e Kërko-s, (D) algoritmet e përdorura dhe të propozuara, (E) nëntë diagrame (Figura 3–11), (F) shtojca shtesë dhe (G) referencat e reja.

**Gjuha dhe stili:** teksti është shkruar në shqip akademik, në vijim të punimit ekzistues (numërim «Figura/Tabela», citime APA). Para dorëzimit duhet lexuar dhe përshtatur nga autori.

---

## 0. Udhëzues: ku futet çdo pjesë në punim

| Pjesa e kësaj shtese | Ku vendoset në punim | Veprim |
|---|---|---|
| **A. Etika e hulumtimit dhe e produktit** | Seksioni 3.5 (aktualisht një paragraf) | Zëvendëso ose zgjero paragrafin e etikës |
| **B. Verifikimi teknik i prototipit** | Seksion i ri **3.6** | Shtoje pas 3.5 |
| **C. Etika, drejtësia dhe përfshirja** | Seksion i ri **4.9** | Shtoje pas 4.8 (Rreziqet) |
| **D. Algoritmet** | Seksion i ri **4.10** | Shtoje pas 4.9 |
| **Figura 3 dhe 4** | Seksioni 4.4 (Rrjedha e pagesës) | Fut pas paragrafit përkatës |
| **Figura 5 dhe 9** | Seksioni 4.5 (Arkitektura) | Fut pas Figurës 2 |
| **Figura 6, 7, 8, 11** | Seksionet 4.10 dhe 4.9 (shih tekstin) | Fut ku citohen |
| **Figura 10** | Seksioni 5.3 (Udhërrëfyesi) | Fut pas paragrafit të fazave |
| **Shtojca D dhe E** | Pas Shtojcës C | Shtoji; përditëso përmbajtjen |
| **Rreshtat shtesë për Shtojcën B** | Tabela e treguesve në Shtojcën B | Shtoji rreshtat e §F.3 |
| **Rekomandimi i tetë + fjali për Përfundime** | Seksionet 5.1–5.2 | Shih §F.4 |
| **Referencat e reja** | Lista e referencave (rend alfabetik) | Shih §G |

**Numërimi:** punimi ka tashmë *Figura 1–2* dhe *Tabela 1*. Kjo shtesë përdor **Figura 3–11** dhe **Tabela 2–6**. Përditëso përmbajtjen (Kapitulli III dhe IV marrin nënseksione të reja).

**Imazhet:** në dosjen `diagrams/png/` (2352 px të gjera, për shtyp) dhe `diagrams/svg/` (vektoriale, për Word/Google Docs). Gjerësia e rekomanduar në faqe: 15–16 cm. Kodi burimor i çdo diagrame (Mermaid) jepet në §E dhe në `diagrams/*.mmd`, për ta ndryshuar lehtë.

---

# A. Seksioni 3.5 i zgjeruar: Besueshmëria, etika dhe kufizimet

> *Zëvendëso tekstin ekzistues të 3.5 me versionin më poshtë. Paragrafi i parë dhe i dyti ruajnë mendimin e tekstit ekzistues.*

Besueshmëria përforcohet duke u dhënë përparësi ligjeve, rregulloreve dhe publikimeve të BQK-së për pretendimet rregullatore dhe statistikore. Kur ka ndryshim ndërmjet një njoftimi të përgjithshëm dhe një rregulloreje, interpretimi mbështetet te teksti normativ për detyrimet ligjore dhe te njoftimi për afatet e zbatimit.

**Etika e hulumtimit.** Ky studim nuk përfshin subjekte njerëzore dhe nuk ka mbledhur të dhëna personale: burimet janë dokumente publike, rregullore dhe të dhëna agregate. Prototipi i përshkruar në seksionin 3.6 përdor vetëm të dhëna sintetike. Bankat, ofruesi i pagesës dhe autorizimi i bankës janë të simuluara dhe të shënuara qartë si simulim në ndërfaqe; për pasojë, asnjë pagesë reale nuk iniciohet dhe asnjë rezultat i simuluar nuk paraqitet si pagesë e kryer. Kur të kryhen intervista dhe pilote me përdorues dhe tregtarë (Faza 1 e udhërrëfyesit, seksioni 5.3), ato do të kërkojnë pëlqim të informuar, minimizim të të dhënave, anonimizim të gjetjeve dhe miratim nga institucioni akademik.

**Etika e produktit.** Nga pikëpamja etike, produkti duhet të zbatojë minimizimin e të dhënave, transparencën dhe pëlqimin e qartë. Në prototip nuk mblidhen kredenciale reale bankare dhe nuk simulohet një pagesë reale si e suksesshme. Kërko duhet të përcaktojë bazën ligjore, afatet e ruajtjes, qasjen, të drejtat e subjekteve dhe masat e sigurisë para operimit (Republic of Kosovo, 2019).

Përveç mbrojtjes së të dhënave, etika e produktit përfshin tri angazhime që trajtohen në seksionin 4.9: (1) **trajtim të barabartë dhe jodiskriminues** të përdoruesve, sidomos në çdo rregull ose model që mund të kufizojë ose shënojë një përdorues; (2) **përfshirje gjuhësore dhe aksesueshmëri**, në mënyrë që shërbimi të jetë i përdorshëm nga persona me aftësi, gjuhë dhe mjete të ndryshme; dhe (3) **dinjitet, privatësi dhe siguri** në funksionet sociale (shpenzime të përbashkëta, kërkesa, njoftime).

Kufizimi kryesor mbetet mungesa e verifikimit primar me përdorues, bankat dhe BQK-në. Këto aktivitete do të prodhonin prova që ky punim nuk pretendon se i ka mbledhur.

---

# B. Seksion i ri 3.6: Verifikimi teknik i prototipit

> *Shënim për autorin: seksioni 3.2 thotë se nuk janë mbledhur të dhëna parësore nga eksperimente me prototip. Ky seksion nuk e kundërshton: përshkruan vetëm **verifikim teknik** (testim softueri), jo studim me përdorues. Përshtate formulimin e 3.2 nëse e përfshin këtë seksion.*

Për të provuar se rrjedha e propozuar në seksionin 4.4 dhe rregullat e përshkruara në 4.10 janë të zbatueshme dhe të pandërhyrë nga gabime logjike, u ndërtua një prototip pa pagesa reale. Prototipi përbëhet nga një aplikacion iOS (SwiftUI), një shtresë e besuar e përkohshme që simulon serverin (me të njëjtat rregulla si skema e bazës së të dhënave PostgreSQL/Supabase), një ofrues pagese i simuluar dhe një skemë PostgreSQL me politika të sigurisë në nivel rreshti (RLS). Të gjitha bankat shfaqen si «bankë e simuluar», dhe ndërfaqja e bankës nuk përmban fusha për fjalëkalim, PIN ose OTP.

Verifikimi u krye me testim të automatizuar (përmbledhur në Tabelën 6, seksioni 4.10.8). Ai provon **korrektësinë logjike** të algoritmeve dhe kontrolleve të sigurisë; nuk provon pranimin nga përdoruesit, mbulimin bankar, pajtueshmërinë rregullatore ose punën me bankë reale. Këto mbeten objekt i fazave 1–3 të udhërrëfyesit.

---

# C. Seksion i ri 4.9: Etika, drejtësia dhe përfshirja në dizajnin e Kërko-s

## 4.9.1 Arsyetimi dhe parimet

Një shërbim pagesash përdoret nga njerëz me gjuhë, aftësi, të ardhura dhe përvojë digjitale shumë të ndryshme. Nëse dizajni, rregullat e rrezikut ose gjuha e ndërfaqes favorizojnë një grup, shërbimi mund të përjashtojë në praktikë persona që ligji i mbron nga diskriminimi. Prandaj, etika këtu trajtohet si kërkesë e dizajnit dhe jo si shtesë përfundimtare. Kërko propozon pesë parime:

1. **Rregulla të njëjta për të gjithë.** Kufijtë, tarifat dhe kontrollet nuk varen nga emri, gjuha, shkrimi, etnia, gjinia, feja, mosha, aftësia, shtetësia ose vendbanimi i përdoruesit.
2. **Mbledhje minimale e të dhënave.** Aplikacioni kërkon vetëm emër, email dhe fjalëkalim; nuk kërkon gjini, datëlindje, adresë, numër telefoni, kontakte ose foto. Të dhënat që nuk mblidhen nuk mund të përdoren kundër askujt.
3. **Asnjë penalizim i automatizuar pa rrugë njerëzore.** Çdo bllokim, kufizim ose shënim duhet të ketë shpjegim, shqyrtim njerëzor dhe mundësi apeli.
4. **Dinjitet në bisedat për para.** Të qenit në borxh është normale mes miqsh; produkti nuk duhet të turpërojë, të presë ose të ekspozojë përdoruesit.
5. **Përdorshmëri për të gjithë.** Aksesueshmëria dhe gjuha janë kërkesa të produktit, jo detaje të fundit të dizajnit.

## 4.9.2 Kuadri normativ i referencës

Kushtetuta e Republikës së Kosovës e garanton mbrojtjen e barabartë ligjore dhe ndalon diskriminimin në baza të ndryshme, përfshirë gjuhën, pronën, gjendjen ekonomike e shoqërore dhe aftësinë e kufizuar (neni 24(2)). Ligji nr. 05/L-021 për mbrojtjen nga diskriminimi, i publikuar në Gazetën Zyrtare më 26 qershor 2015, përcakton në nenin 1 një kornizë të përgjithshme kundër diskriminimit në baza që përfshijnë, ndër të tjera, kombësinë, burimin shoqëror, racën, etninë, gjininë, identitetin gjinor, orientimin seksual, gjuhën, shtetësinë, fenë, moshën, gjendjen familjare ose martesore, pasurinë, shëndetin, aftësinë e kufizuar dhe «çdo bazë tjetër» (Qeveria e Republikës së Kosovës, 2023). Për përpunimin e të dhënave personale vlen Ligji nr. 06/L-082 (Republic of Kosovo, 2019).

> **Kujdes:** nuk është verifikuar në ç'masë Ligji 05/L-021 zbatohet drejtpërdrejt për ofrues privatë shërbimesh financiare; raporti i vlerësimit ex-post trajton, ndër të tjera, mospërputhjet me legjislacionin e punës për rastet e diskriminimit në sektorin privat, dhe nuk e konfirmon një shtrirje për shërbimet financiare. Ky është pikërisht lloji i pyetjes për opinionin ligjor të rekomanduar në seksionin 5.2. Kërko duhet ta trajtojë parimin e mospërjashtimit si standard të vetin, pavarësisht nga shtrirja e saktë e ligjit.

Për aksesueshmërinë, Direktiva (EU) 2019/882 (Akti Evropian i Aksesueshmërisë) përfshin shërbimet e pagesave dhe aplikacionet mobile në Bashkimin Evropian, me afat zbatimi 28 qershor 2025; standardi teknik i referuar është EN 301 549, që përfshin WCAG 2.1 AA për përmbajtjen web. Kosova nuk është shtet anëtar, ndaj këto përdoren këtu si **pikë referimi**, jo si detyrim; zbatimi mbetet për t'u konfirmuar, sidomos nëse Kërko shërben përdorues në BE ose bashkëpunon me partnerë evropianë. Edhe Bordi i Pagesave të Detajit në Euro (Euro Retail Payments Board, ERPB) ka botuar rekomandime për pagesa elektronike të aksesueshme (ERPB, n.d.).

## 4.9.3 Drejtësia algoritmike: rreziqet dhe rregullat e Kërko-s

Kontrollet e mashtrimit dhe të rrezikut janë të nevojshme në çdo shërbim pagese; megjithatë, literatura tregon se ato mund të prodhojnë pasoja të pabarabarta. Kamalaruban et al. (2024) auditojnë metrika drejtësie në modele të mashtrimit me transaksione dhe raportojnë se paragjykimi shfaqet si në cilësinë e shërbimit (p.sh. refuzime të gabuara) ashtu edhe në mbrojtjen nga mashtrimi, se disa metrika e zbulojnë diferencën vetëm pas normalizimit për çekuilibrin e klasave, dhe se **heqja e atributeve të ndjeshme (si gjinia) nuk e zvogëlon paragjykimin**, sepse tipare të tjera veprojnë si zëvendësues. Pombal et al. (2022) argumentojnë se padrejtësia lind nga ndërveprimi mes modelit dhe paragjykimeve të të dhënave, jo nga njëra prej tyre vetëm, dhe se zgjidhjet e thjeshta të parapërpunimit e balancojnë gabimin mes grupeve vetëm nën kushte të caktuara. Barocas dhe Selbst (2016) dhe Mehrabi et al. (2021) japin kornizën më të gjerë: të dhënat historike mund të riprodhojnë pabarazi, dhe zëvendësuesit e atributeve të mbrojtura mund të prodhojnë ndikim të pabarabartë pa qëllim diskriminues.

Nga kjo rrjedhin katër rregulla për Kërko-n:

1. **Mos përdor atribute të mbrojtura ose zëvendësues të tyre** si tipare të rrezikut: emrin, gjuhën, shkrimin (latin/cirilik), vendndodhjen, llojin e pajisjes ose rrjetit, moshën, shtetësinë.
2. **Rregullat llogariten si modele.** Edhe një rregull i thjeshtë mund të diskriminojë; ai duhet vlerësuar njësoj (Tabela 2).
3. **Fillo me rregulla të njëjta për të gjithë** (kufij shumash dhe shpejtësie), dhe shto modele të mësimit të makinës vetëm kur ka të dhëna të etiketuara nga një pilot real.
4. **Çdo vendim ka shpjegim, shqyrtim njerëzor dhe apel;** nuk ka bllokim të përhershëm të automatizuar.

**Tabela 2.** Shembuj rregullash rreziku, rreziku i tyre diskriminues dhe alternativa neutrale.

| Rregulla ose tipar i mundshëm | Rreziku diskriminues | Alternativa e propozuar |
|---|---|---|
| Ndryshime të shpeshta të emrit të shfaqur | Disavantazhon persona që e ndryshojnë emrin ligjërisht (martesë, tranzicion gjinor, shkrim i ndryshëm) | Kufizo ndryshimet vetëm sa për rrezikun e imitimit të markës; verifikim i emrit përmes PISP/KYB; shqyrtim njerëzor |
| «Llogari e re + shumë e madhe» | Disavantazhon të ardhurit rishtas, diasporën e rikthyer, tregtarët e rinj | Kufij që rriten sipas sjelljes së vetë përdoruesit, jo sipas «moshës së llogarisë» si zëvendësues i origjinës |
| Ngjashmëri e emrit me marka ose banka | Funksionon dobët për emra jo-anglisht ose me diakritikë (ë, ç, đ), prodhon refuzime të gabuara | Normalizim i diakritikëve; listë e rishikuar nga njeriu; testim me emra shqip dhe serbisht |
| Gjuha, shkrimi ose vendndodhja si sinjal | Zëvendësues i etnisë ose rajonit | **Mos përdor** |
| Lloji i pajisjes ose rrjetit | Zëvendësues i të ardhurave | **Mos përdor** |
| Shpejtësia e kërkesave për përdorues (velocity) | Neutral nëse kufijtë janë të njëjtë dhe të dokumentuar | **Preferohet**: kufij të njëjtë për të gjithë |
| Shuma kundrejt historikut të vetë përdoruesit | Neutral | **Preferohet** |

Figura 8 paraqet portën e drejtësisë që çdo rregull ose model duhet të kalojë para përdorimit.

*[Fut këtu **Figurën 8**.]*

**Një tension që duhet pranuar:** për të matur normat e gabimit sipas grupeve nevojiten të dhëna për grupet, ndërsa parimi i minimizimit (4.9.1) kërkon që të mos mblidhen. Zgjidhjet e mundshme janë: (i) testim kundërfaktik me emra dhe shkrime të ndryshme (p.sh. i njëjti rast me emër shqip, serb, turk), që nuk kërkon të dhëna personale reale; (ii) anketa vullnetare dhe anonime në pilot; (iii) të dhëna të agreguara nga partnerët (bankat, PISP-i) kur lejohet ligjërisht. Zgjedhja duhet të bëhet me këshillim ligjor për mbrojtjen e të dhënave.

## 4.9.4 Përfshirja gjuhësore dhe aksesueshmëria

**Gjuha.** Gjuhët zyrtare në Kosovë janë shqipja dhe serbishtja (Kushtetuta, neni 5†); gjuhë të tjera (turqisht, boshnjakisht, romani) kanë status të veçantë në nivel komunal†. Gjuha është gjithashtu bazë e mbrojtur nga diskriminimi (4.9.2). Një aplikacion pagesash vetëm në anglisht do të përjashtonte në praktikë shumë përdorues. Prototipi përfshin tani shqipen dhe anglishten për çdo ekran, me **ndërrim të gjuhës brenda aplikacionit** (në Profil dhe në ekranin e hyrjes), që ndryshon menjëherë edhe mesazhet e gabimit, emrat e statuseve, datat dhe fjalitë e historikut. Përkthimi shqip është draft dhe duhet rishikuar nga folës amtare; serbishtja (latin e cirilik), boshnjakishtja dhe turqishtja janë të planifikuara. Në përkthim janë marrë dy vendime etike: përdorim i gjuhës së gjinisht neutrale për personat që janë variabël, dhe shmangie e rasave të emrave të përdoruesve (p.sh. «Pagesë nga Elira te Arta» në vend të formave që kërkojnë deklinim).

**Emrat dhe shkrimet.** Emrat në çdo shkrim (me ë, ç, đ, cirilik, turqisht) funksionojnë në kërkesa, grupe dhe shpenzime. Kërkimi është i pandjeshëm ndaj shkronjave të mëdha dhe diakritikëve, përfshirë shkronja që nuk zbërthehen si «bazë + diakritik» (Đ, Ł, ı) dhe me trajtën e shkruar «dj» për «đ» (p.sh. «Djordjevic» gjen «Đorđević»). Kjo u zbulua gjatë testimit: kërkimi standard i sistemit e anashkalonte «Đ».

**Aksesueshmëria.** Prototipi përdor madhësi teksti dinamike (Dynamic Type), objekte prekjeje të paktën 44 pt, etiketa për lexuesin e ekranit, dhe statuse që nuk shprehen vetëm me ngjyrë. Nuk është kryer ende auditim me VoiceOver, madhësi të mëdha teksti, kontrast dhe pamje për verbëri ngjyrash në pajisje reale; kjo është kusht para pilotimit.

## 4.9.5 Përfshirja financiare dhe grupet e prekshme

- **Paguesi pa llogari bankare ose pa bankë të integruar** nuk mund të paguajë një kërkesë të inicuar përmes PISP-it; për grupet e shpenzimeve, prototipi lejon **shlyerje me para të gatshme** të regjistruara nga njerëzit, dhe shton anëtarë **sipas emrit** (pa llogari Kërko).
- **Hyrja vetëm me email** përjashton persona pa email; hyrja me numër telefoni do të ndihmonte, por kërkon SMS dhe mbrojtje nga abuzimi, ndaj duhet vendosur me vetëdije.
- **Të mitur:** nevojitet moshë minimale dhe rregull për kujdestarin (pyetje ligjore).
- **Lidhje e dobët dhe pajisje të vjetra:** ekranet duhet të jenë të lehta, me gjendje të qarta ngarkimi dhe gabimi.
- **Tarifat:** kërkesat personale të mbeten pa tarifë; asnjë marzh i fshehur (seksioni 4.7).

## 4.9.6 Dinjiteti, privatësia dhe abuzimi në funksionet sociale

- **Dukshmëria e bilanceve.** Anëtarët e një grupi shohin bilancet e njëri-tjetrit (është e nevojshme për shlyerjen). Para anëtarësimit duhet njoftim i qartë: «Anëtarët mund të shohin bilancet e njëri-tjetrit».
- **Toni.** Pa renditje publike të «kush ka borxh më shumë» dhe pa shënime që turpërojnë; kujtesat (kur të ndërtohen) janë të buta, të kufizuara në numër, me pëlqim të kërkuesit dhe të heshtshme lehtë nga paguesi.
- **Abuzimi dhe imitimi.** Emri dhe përshkrimi i një kërkese shkruhen nga kërkuesi dhe mund të përdoren për ngacmim ose imitim (shih rreziqet e 4.8). Nevojiten «Raporto kërkesën», «Blloko kërkuesin», kufizime shpejtësie, emra të verifikuar përmes PISP/KYB dhe shenjë «krijuar nga përdorues i paverifikuar».
- **Persona të shtuar sipas emrit** nuk shohin asnjë të dhënë të tyre në Kërko; shtimi i emrit të dikujt tjetër është përpunim i të dhënave personale dhe kërkon udhëzim për administruesin dhe të drejtë fshirjeje.

## 4.9.7 Qeverisja dhe lista e kontrollit

**Tabela 3.** Statusi i masave etike në prototip dhe hapi tjetër.

| Masa | Statusi në prototip | Hapi tjetër |
|---|---|---|
| Mbledhje minimale e të dhënave (emër, email) | Zbatuar | — |
| Asnjë kredencial, PIN ose OTP i bankës | Zbatuar (ndërfaqja nuk ka fusha) | — |
| Kufij të njëjtë për të gjithë (0.50–1,000 euro për kërkesë) | Zbatuar | Rishikim pas pilotit |
| Rrumbullakim i drejtë i ndarjes (rotacion i centit të mbetur) | Zbatuar dhe testuar | — |
| Emra në çdo shkrim; kërkim pa ndjeshmëri ndaj diakritikëve | Zbatuar dhe testuar | — |
| Statuse jo vetëm me ngjyrë; teksti dinamik; objekte ≥ 44 pt | Zbatuar pjesërisht | Auditim në pajisje |
| Shqip dhe anglisht, ndërrim brenda aplikacionit | Zbatuar (draft) | Rishikim nga folës amtare |
| Serbisht, boshnjakisht, turqisht | E planifikuar | Përkthim dhe rishikim |
| Njoftim për dukshmërinë e bilanceve në grup | E planifikuar | Dizajn dhe test |
| Raporto/Blloko kërkuesin; emra të verifikuar | E planifikuar | Dizajn me PISP/KYB |
| Fshirje llogarie dhe politikë ruajtjeje | E planifikuar | Këshillim ligjor |
| Porta e drejtësisë para çdo rregulle/modeli (Figura 8) | Procedurë e propozuar | Futje në SDLC |
| Testim me përdorues të larmishëm (të moshuar, verbër, folës shqip e serbisht, me pajisje të thjeshta) | E planifikuar | Faza 1 |

Para çdo pilot duhet kryer një **rishikim i shkurtër i drejtësisë dhe aksesueshmërisë** (Shtojca D) dhe duhet vendosur një kanal ankesash me afat përgjigjeje.

## 4.9.8 Kufizime të këtij seksioni

Ky seksion bazohet në literaturë, burime ligjore të shqyrtuara dhe verifikim teknik të prototipit, jo në studim me përdorues. Referencat mbi drejtësinë e algoritmeve vijnë kryesisht nga fusha e bankave dhe mashtrimit në kontekste të tjera dhe nuk provojnë ndikim në Kosovë. Shtrirja ligjore e mbrojtjes nga diskriminimi për ofruesit privatë të pagesave kërkon opinion ligjor. Përkthimi shqip dhe vlerësimi i aksesueshmërisë nuk janë rishikuar nga palë të treta.

---

# D. Seksion i ri 4.10: Algoritmet e përdorura dhe të propozuara

## 4.10.1 Pasqyra

Korrektësia e një shërbimi pagese varet nga disa algoritme të vogla por kritike: ndarja e shumave, llogaritja e bilanceve, verifikimi i njoftimeve, kontrolli i gjendjeve dhe gjenerimi i identifikuesve. Këtu përshkruhen ato që janë zbatuar në prototip dhe ato që propozohen për fazat e ardhshme. Tabela 4 i përmbledh; pseudokodi është në Shtojcën E.

**Tabela 4.** Algoritmet e Kërko-s: detyra, kompleksiteti dhe statusi.

| Algoritmi | Detyra | Kompleksiteti | Statusi | Verifikimi |
|---|---|---|---|---|
| Ndarja me mbetjet më të mëdha | Ndan një shumë në cent pa humbur asnjë cent | O(n log n) | Zbatuar | 500 raste të rastësishme |
| Bilance neto + minimizim transfertash (DP mbi nënbashkësi) | Sa më pak pagesa për të shlyer grupin | O(m·2<sup>m</sup>), m ≤ 12; përndryshe O(m log m) | Zbatuar | 300 + 200 raste të rastësishme |
| Verifikim HMAC-SHA256 me dritare kohore | Autenticitet i njoftimeve të ofruesit | O(L), L = gjatësia e mesazhit | Zbatuar | Teste + vektor ndër-gjuhësh |
| Idempotencë dhe heqje e dublikatëve | Asnjë pagesë e dyfishtë | O(1) me çelës unik | Zbatuar | Teste të njëkohshme |
| Makina e gjendjeve (8 gjendje, 14 kalime) | Kalime të lejuara të statusit | O(1) | Zbatuar | 64 çiftet (TypeScript); kalimet kryesore (Swift, SQL) |
| Token i rastësishëm 192-bit | Link i pamundur për t'u hamendësuar | O(1) | Zbatuar | Teste të unike |
| Kufizim shpejtësie (token bucket) | Mbrojtje nga abuzimi | O(1) për kërkesë | **Propozuar** | — |
| Pajtim me përputhje të pjesshme | Lidhje pagese–kërkesë pa referencë | O(n·m) për krahasim | **Propozuar** | — |
| Vlerësim rreziku (rregulla → GBDT + Isolation Forest) | Zbulim mashtrimi | Varet nga modeli | **Propozuar** | — |

## 4.10.2 Ndarja e shpenzimeve

Të gjitha shumat ruhen si **numra të plotë centësh**; asnjë llogaritje financiare nuk përdor numra me presje lundruese. Le të jetë *T* totali në cent dhe *n* numri i pjesëmarrësve.

- **Ndarje e barabartë.** Çdo pjesëmarrës merr ⌊T/n⌋ cent, dhe *r = T mod n* pjesëmarrës marrin edhe një cent shtesë. Pjesëmarrësit renditen në mënyrë të qëndrueshme dhe fillimi **rrotullohet** sipas identifikuesit të shpenzimit, që i njëjti person të mos marrë gjithmonë centin e mbetur.
- **Shuma të personalizuara.** Çdo shumë a_i ≥ 0 dhe Σ a_i = T; përndryshe refuzohet.
- **Përqindje.** Përqindjet ruhen si pikë bazë (10,000 = 100%) dhe duhet Σ b_i = 10,000. Pjesët llogariten me **metodën e mbetjeve më të mëdha** (Hamilton; Balinski & Young, 1982†): s_i = ⌊T·b_i / 10,000⌋; mbetja R = T − Σ s_i plotëson 0 ≤ R < n; R cent shtesë u jepen pjesëmarrësve me **mbetjen më të madhe** ρ_i = (T·b_i) mod 10,000, me barazim sipas identifikuesit.

**Vetitë.** (i) Σ pjesëve = T në çdo rast (është ruajtur me kontroll në kod, jo vetëm në teste); (ii) çdo pjesë ndryshon nga vlera e saktë me më pak se një cent. **Arsyetimi:** secila pjesë e rrumbullakuar poshtë humbet një thyesë të një centi, ndaj shuma e humbjeve është një numër i plotë nën *n*, që shpërndahet si centë shtesë.

## 4.10.3 Bilancet neto dhe minimizimi i transfertave

**Bilanci.** Për anëtarin *i*: paguar P_i, pjesë S_i, pagesa të dërguara X_i dhe të marra Y_i (vetëm të **konfirmuara**). Bilanci neto është N_i = P_i − S_i + X_i − Y_i. Pozitiv do të thotë që të tjerët i detyrohen atij. Shuma Σ N_i = 0 sepse Σ P_i = Σ S_i (pjesët e çdo shpenzimi shumohen në totalin e tij) dhe Σ X_i = Σ Y_i. Ky është një **invariant** që kontrollohet; nëse shkelet, nuk jepet asnjë sugjerim (Figura 6).

**Problemi.** Duhet gjetur numri më i vogël i transfertave (i → j, shumë) që i sjellin të gjitha bilancet në zero. Sipas Verhoeff (2004), problemi i minimizimit të numrit të pagesave është NP-i vështirë në rastin e përgjithshëm.

**Kufiri i poshtëm.** Në grafin e transfertave, çdo komponent i lidhur C duhet të ketë shumë zero Σ_{i∈C} N_i = 0, dhe një komponent me |C| nyje ka të paktën |C| − 1 degë. Le të jetë *m* numri i anëtarëve me bilanc jo-zero dhe *k* numri maksimal i nënbashkësive të ndara me shumë zero. Atëherë numri i transfertave është të paktën **m − k**. Ky kufi arrihet: brenda një nënbashkësie me *s* anëtarë, algoritmi i pangopur (debitori më i madh paguan kreditorin më të madh) mbaron me më së shumti *s − 1* transferta, sepse çdo transfertë shlyen të paktën një anëtar, dhe e fundit shlyen dy.

**Llogaritja e *k*.** Për *m ≤ 12* përdoret programim dinamik mbi nënbashkësi: dp[S] = max_{i ∈ S} dp[S∖{i}] + [Σ_{S} N = 0], që jep numrin maksimal të prefikseve me shumë zero mbi të gjitha renditjet; rindërtimi i një renditjeje optimale ndan anëtarët në grupe. Koha është O(m·2<sup>m</sup>) dhe kujtesa O(2<sup>m</sup>) — për m = 12 rreth 49 mijë veprime. Për *m > 12* përdoret vetëm algoritmi i pangopur, që garanton më së shumti *m − 1* transferta por jo domosdoshmërisht numrin më të vogël.

**Shembuj.** (1) Alex paguan 60 euro, John 30, Sara 0; secili ka pjesë 30. Bilancet janë +30, 0, −30; m = 2, k = 1, pra **1 transfertë**: Sara paguan Alex 30 euro. (2) Bilancet {+5, −3, −2} dhe {+4, −4} (në euro) përbëhen nga dy grupe të pavarura: m = 5, k = 2, pra **3 transferta**; një algoritëm i pangopur i thjeshtë mbi të gjithë grupin jep 4.

*[Fut këtu **Figurën 6**.]*

**Pagesat në grup nuk janë pagesa të verifikuara.** Një pagesë mes miqve regjistrohet nga njerëzit: paguesi e shënon «pagova», marrësi e konfirmon (ose marrësi e regjistron direkt). Bilancet ndryshojnë vetëm pas konfirmimit. Shtresa e besuar kontrollon që shuma të mos kalojë borxhin e paguesit dhe kreditin e marrësit, duke llogaritur edhe pagesat në pritje, që dy pagesa në pritje të mos mbipaguajnë së bashku (Figura 7). Kërko nuk lëviz dhe nuk verifikon këto para; për para të verifikuara përdoret kërkesa për pagesë me konfirmim nga ofruesi (4.4).

*[Fut këtu **Figurën 7**.]*

## 4.10.4 Verifikimi i njoftimeve dhe idempotenca

Statusi PAGUAR lejohet vetëm pas njoftimit të nënshkruar nga ofruesi. Mesazhi nënshkruhet me HMAC-SHA256 mbi vargun «koha.trupi» (Krawczyk et al., 1997†); marrësi e rillogarit mbi **bajtët e papërpunuar** të trupit dhe e krahason me kohë konstante. Pranohen vetëm mesazhe brenda ±300 sekondave. Çdo ngjarje ka identifikues unik; çifti (ofrues, identifikues ngjarjeje) ruhet në një tabelë me çelës primar, kështu që ripërpunimi bëhet pa efekt. Përpjekja gjithashtu ka çelës idempotence nga paguesi, dhe referenca te ofruesi llogaritet përcaktueshëm nga (kërkesa, çelësi), që dy klikime ose riprovime të kthejnë të njëjtën seancë.

**Tabela 5.** Kërcënimi, kontrolli dhe verifikimi.

| Kërcënimi | Kontrolli | Verifikimi |
|---|---|---|
| Njoftim i falsifikuar ose pa nënshkrim | HMAC me sekret të ofruesit | Teste për nënshkrim të gabuar, mungues, të prishur |
| Trup i ndryshuar pas nënshkrimit | HMAC mbi bajtët e papërpunuar | Test me trup të ndryshuar |
| Rikthim i një njoftimi të vjetër (replay) | Dritare kohore ±300 s | Teste për kohë të vjetër dhe të ardhme |
| Dërgim i dyfishtë | Çelës unik (ofrues, ID ngjarjeje) | Test dublikati: një kalim i vetëm në «paguar» |
| Ngjarje jashtë rendit | Kontroll kalimi në makinën e gjendjeve | Test «pending pas succeeded» |
| Shumë ose monedhë e gabuar | Përputhje me përpjekjen | Test mospërputhjeje, regjistrim auditimi |
| Sukses pas anulimit | Nuk ndryshon statusin, shënohet për shqyrtim manual | Test «sukses i vonuar» |
| Dy kërkesa të njëkohshme | Çelës idempotence + kufizim unik + kyçje rreshti | Test i njëkohshëm: një përpjekje e vetme |
| Ridrejtimi i shfletuesit si «provë» | Statusi vjen vetëm nga serveri | Test: pa njoftim, statusi mbetet «në pritje» |

*[Fut këtu **Figurën 4**, pas këtij paragrafi, ose në seksionin 4.4.]*

## 4.10.5 Makina e gjendjeve

Kërkesa ka tetë gjendje dhe 14 kalime të lejuara (Figura 5). Rregulla kryesore: një pagesë **në pritje** te banka nuk anulohet dhe nuk skadon (pasi nuk mund të supozohet se një pagesë në rrjedhë është anulueshme); një kërkesë e dështuar mund të riprovohet deri në skadim; një kërkesë e paguar mund vetëm të kthehet. Tabela e kalimeve është zbatuar në tre vende (aplikacion, funksione të bazës së të dhënave, funksione të serverit) që mbahen në përputhje me dorë. Testi i funksioneve të serverit krahason të 64 çiftet e gjendjeve me tabelën e pritur, ndërsa testet në Swift dhe SQL provojnë kalimet e lejuara dhe të ndaluara më të rëndësishme; kjo është një kufizim, sepse nuk ka ende test automatik që krahason të tre zbatimet direkt me njëri-tjetrin.

*[Fut këtu **Figurën 5**.]*

## 4.10.6 Identifikuesit e linkut

Linku përmban një token të rastësishëm prej 24 bajtësh (192 bit) nga gjeneratorë kriptografik (në aplikacion `SecRandomCopyBytes`, në bazën e të dhënave `pgcrypto`), të koduar base64url në 32 shkronja; nuk përdoren numra rendorë. Probabiliteti që një sulmues të gjejë një token aktiv me hamendje është afërsisht q·N / 2<sup>192</sup>, ku *q* është numri i përpjekjeve dhe *N* numri i tokenëve aktivë. Edhe me 10<sup>12</sup> përpjekje në sekondë për 10<sup>9</sup> sekonda (rreth 32 vjet) dhe 10<sup>9</sup> tokenë aktivë, probabiliteti është rreth 1.6 × 10<sup>−28</sup>. Prandaj hamendja nuk është kërcënim; kërcënimi real është **fërkimi i shumëfishtë** (abuzimi me shpejtësi), i trajtuar nga kufizimi i shpejtësisë më poshtë. Referenca e shkurtër për njerëzit (p.sh. «KRK-7F3Q9», 32<sup>5</sup> ≈ 33.5 milionë kombinime) nuk është sekret; shërben vetëm për identifikim dhe nuk jep qasje.

## 4.10.7 Algoritmet e propozuara (jo të zbatuara)

**a) Kufizimi i shpejtësisë.** Pikat publike (hapja e linkut, nisja e pagesës, regjistrimi) duhet mbrojtur nga abuzimi. *Token bucket* lejon rafale të shkurtra por mban një normë mesatare (Tanenbaum & Wetherall, 2011†); dritarja rrëshqitëse jep kufij të ngushtë pa rafale. Propozohet token bucket me çelës (adresë IP, token kërkese) dhe gjendje në bazën e të dhënave, ku një rresht me «tokenë» dhe «koha e fundit» përditësohet atomikisht. Kostoja për kërkesë është O(1). Figura 11 tregon logjikën; kur refuzohet kërkesa, kthehet 429 me kokën *Retry-After* dhe regjistrohet për alarm.

*[Fut këtu **Figurën 11**.]*

**b) Pajtimi.** Për lidhjen e pagesave me kërkesat, hapi i parë është përputhja e saktë (referenca unike e kërkesës dhe e ofruesit); kjo mjafton për rrjedhën kryesore. Përputhja e pjesshme nevojitet vetëm nëse pajtohet me ekstrakte bankare ose sisteme tregtarësh: (1) referencë e saktë; (2) shumë e saktë + emër; (3) rezultat i peshuar nga shuma (me tolerancë të vogël), data dhe ngjashmëria e emrave (distanca Levenshtein e normalizuar, pas normalizimit të diakritikëve; Levenshtein, 1966†), me nivele besueshmërie: pranim automatik, shqyrtim njerëzor, pa përputhje. Një përputhje e pjesshme nuk pranohet kurrë automatikisht pa kontroll të shumës.

**c) Vlerësimi i rrezikut.** Faza 1: rregulla të njëjta për të gjithë (kufij shumash dhe shpejtësie, historik i vetë përdoruesit). Faza 2, vetëm me të dhëna të etiketuara nga një pilot: pema të përforcuara me gradient (GBDT; Chen & Guestrin, 2016†) dhe *Isolation Forest* për anomali (Liu et al., 2008†), me shënim në «lejo / shqyrto / blloko». Çdo model kalon portën e drejtësisë (Figura 8) dhe monitorohet me metrika si diferenca e mundësisë së barabartë (Hardt et al., 2016†). Siç u tha në 4.9.3, matja e drejtësisë kërkon zgjidhje që nuk cenojnë minimizimin e të dhënave.

**d) Kujtesat.** Fillon me një sekuencë të fiksuar (p.sh. 1 ditë para skadimit, ditën e skadimit, 3 ditë pas). Parashikimi i kohës optimale sipas paguesit kërkon histori të përsëritur dhe duhet testuar kundrejt rrezikut të presionit; pretendimet e shitësve për përmirësim të ndjeshëm të pagesave nuk janë provuar nga burime të pavarura dhe nuk përdoren këtu.

## 4.10.8 Rezultatet e verifikimit teknik

**Tabela 6.** Testet e prototipit (gjendja më 11 nëntor 2026).

| Grupi | Numri | Çfarë mbulon |
|---|---|---|
| Teste njësie (Swift) | 82 | Para, gjendje, nënshkrime, ndarje, bilance, leje grupi, verifikim të njoftimeve, kërkim, lokalizim; përfshin teste me raste të rastësishme (500 raste ndarjeje, 300 bilancesh dhe 200 kontrolle të shumës zero) |
| Teste të ndërfaqes (iPhone simulator) | 7 | Rrjedha e pagesës, rrjedha e grupeve, ekranet shqip, pagesa e paguesit deri në sukses, ndërrimi i gjuhës |
| Teste SQL | 57 pohime | RLS, asnjë shkrim i drejtpërdrejtë nga klienti, auditim vetëm shtim, idempotencë, gjendje; plus dy kontrolle të qëllimshme që provojnë se testet zbulojnë shkelje të RLS |
| Teste TypeScript | 5 | Nënshkrim (me vektor të përbashkët me Swift), makina e gjendjeve |
| Skenar fund-për-fund | 1 | Funksionet reale të serverit kundrejt skemës reale: nisje, idempotencë, njoftim i falsifikuar (401), aprovim, dublikat, refuzim dhe riprovim |

**Kufizime të verifikimit:** prototipi nuk është provuar në pajisje fizike; funksionet e serverit u ekzekutuan në Node me një shtresë zëvendësuese për mjedisin Deno, jo në Supabase real; asnjë përdorues real nuk e ka testuar; ofruesi i pagesës është i simuluar. Prandaj Tabela 6 provon **korrektësi logjike**, jo gatishmëri operative.

## 4.10.9 Kufizime të këtij seksioni

Algoritmi i minimizimit është optimal vetëm për grupe deri në 12 persona. Pretendimi i kufirit poshtëm m − k është dhënë me skicë prove, jo me prove të plotë formale. Algoritmet e propozuara (4.10.7) janë vetëm dizajn dhe nuk janë matur në praktikë.

---

# E. Diagramet (Figura 3–11)

> Çdo figurë ka: titullin e propozuar, vendin ku futet, imazhin, dhe kodin Mermaid (redaktoje në `diagrams/*.mmd` ose në mermaid.live, pastaj rigjenero).
> Për të rigjeneruar imazhet: `npx -y @mermaid-js/mermaid-cli -i diagrams/03-rrjedha-e-pageses.mmd -o diagrams/png/03-rrjedha-e-pageses.png -b white -s 3`

### Figura 3. Rrjedha e propozuar e pagesës (diagram sekuence)
**Vendi:** seksioni 4.4, pas paragrafit që përshkruan hapat e rrjedhës.
**Titulli:** *Figura 3. Rrjedha e propozuar e pagesës: nga kërkesa te statusi i verifikuar. Burimi: përpunim i autorit.*
**Teksti lidhës:** «Figura 3 paraqet sekuencën e plotë të rrjedhës: ridrejtimi i shfletuesit te faqja e suksesit nuk shërben si provë; statusi PAGUAR vendoset vetëm pas njoftimit të nënshkruar dhe verifikimit nga backend-i.»

![Figura 3](diagrams/png/03-rrjedha-e-pageses.png)

```mermaid
sequenceDiagram
    autonumber
    actor K as Kërkuesi
    participant B as Backend-i i Kërko-s
    actor P as Paguesi (shfletuesi)
    participant O as PISP / ofruesi teknik
    participant A as Banka e paguesit (ASPSP)
    participant T as TIPS-K (shlyerja)

    K->>B: Krijon kërkesën (shuma, përshkrimi, afati)
    B-->>K: Link publik dhe kod QR (token i rastësishëm 192-bit)
    K->>P: Ndan linkun (WhatsApp, Viber, SMS)
    P->>B: Hap linkun
    B-->>P: Faqja: përfituesi, shuma, referenca, bankat e integruara
    P->>B: Zgjedh bankën (me çelës idempotence)
    B->>O: Krijon inicim pagese (idempotent)
    O-->>B: Referenca e inicimit dhe adresa e autorizimit
    B-->>P: Ridrejton te banka
    P->>A: Autentikim i fortë (SCA) dhe autorizim
    Note over P,A: Kërko nuk sheh fjalëkalimin, PIN-in ose OTP-në
    A->>T: Urdhër transferi (nëse banka është pjesëmarrëse)
    T-->>A: Shlyerje
    A-->>O: Statusi i pagesës
    O->>B: Njoftim i nënshkruar (webhook)
    Note over B,O: Backend-i verifikon nënshkrimin, kohën, ID-në e ngjarjes,<br/>shumën, monedhën dhe përfituesin
    B-->>K: Statusi PAGUAR (vetëm pas verifikimit)
    B-->>P: Faqja e rezultatit (statusi vjen nga serveri)
    Note over P,B: Ridrejtimi i shfletuesit te faqja "sukses" nuk është provë pagese
```

### Figura 4. Verifikimi i njoftimit të ofruesit (diagram sekuence me degëzime)
**Vendi:** seksioni 4.4 ose 4.10.4.
**Titulli:** *Figura 4. Verifikimi i njoftimit të ofruesit: nënshkrimi, dritarja kohore, dublikatet dhe kalimet e lejuara. Burimi: përpunim i autorit.*

![Figura 4](diagrams/png/04-verifikimi-i-njoftimit.png)

```mermaid
sequenceDiagram
    autonumber
    participant O as Ofruesi i pagesës
    participant E as Pika e njoftimeve (webhook)
    participant D as Baza e të dhënave
    participant L as Regjistri i auditimit

    O->>E: Njoftim (trupi bruto + nënshkrimi HMAC + koha)
    E->>E: Llogarit HMAC-SHA256 mbi "koha.trupi"
    alt Nënshkrimi mungon ose është i pasaktë
        E-->>O: 401 (asnjë ndryshim gjendjeje)
        E->>L: Regjistron refuzimin
    else Koha jashtë dritares ±5 minuta (rikthim i vjetër)
        E-->>O: 401 (asnjë ndryshim gjendjeje)
    else Nënshkrimi i vlefshëm
        E->>D: Kërkon përpjekjen sipas referencës së ofruesit
        alt Referencë e panjohur
            E-->>O: 404
        else ID-ja e ngjarjes është përpunuar tashmë (dublikat)
            E->>L: Regjistron "dublikat i shpërfillur"
            E-->>O: 200 (pa ndryshim)
        else Shuma ose monedha ≠ përpjekja
            E->>L: Regjistron refuzimin, kërkon pajtim
            E-->>O: 200 (refuzuar dhe i regjistruar)
        else Kalim i palejuar (p.sh. sukses pas anulimit)
            E->>L: Shënon "kërkon shqyrtim manual"
            E-->>O: 200 (nuk ndryshon statusin)
        else Kalim i lejuar
            E->>D: Ruan ID-në e ngjarjes dhe përditëson gjendjen (në një transaksion)
            E->>L: Regjistron ngjarjen e statusit
            E-->>O: 200 (aplikuar)
        end
    end
```

### Figura 5. Gjendjet e kërkesës (diagram gjendjesh)
**Vendi:** seksioni 4.5, ku paragrafi përmend gjendjet «created, awaiting_payer, pending, succeeded, failed, cancelled, expired dhe refunded».
**Titulli:** *Figura 5. Gjendjet e kërkesës për pagesë dhe kalimet e lejuara. Burimi: përpunim i autorit.*

![Figura 5](diagrams/png/05-gjendjet-e-kerkeses.png)

```mermaid
flowchart TB
    START(("●")) -- "krijohet kërkesa" --> created
    subgraph OPEN["Gjendje të hapura: pranojnë pagesë ose anulim"]
        direction LR
        created["created"] -- "paguesi zgjedh bankën" --> awaiting_payer["awaiting_payer"]
        awaiting_payer -- "banka refuzon" --> failed["failed"]
        failed -- "riprovim i paguesit" --> awaiting_payer
    end
    awaiting_payer -- "banka pa vendim final" --> pending["pending<br/>nuk anulohet dhe nuk skadon"]
    awaiting_payer -- "njoftim i verifikuar" --> succeeded["succeeded"]
    pending -- "njoftim i verifikuar" --> succeeded
    pending -- "njoftim i verifikuar" --> failed
    succeeded -- "kthim, nëse mbështetet" --> refunded(["refunded"])
    OPEN -- "kërkuesi anulon" --> cancelled(["cancelled"])
    OPEN -- "kalon afati" --> expired(["expired"])
```

### Figura 6. Algoritmi i shlyerjes së shpenzimeve (diagram rrjedhe)
**Vendi:** seksioni 4.10.3.
**Titulli:** *Figura 6. Algoritmi i bilanceve neto dhe i minimizimit të transfertave. Burimi: përpunim i autorit.*

![Figura 6](diagrams/png/06-algoritmi-i-shlyerjes.png)

```mermaid
flowchart TB
    A["1. Hyrja: shpenzimet e regjistruara dhe pagesat e konfirmuara"] --> B["2. Bilanci neto për çdo anëtar:<br/>paguar − pjesa + dërguar − marrë"]
    B --> C{{"3. Shuma e bilanceve = 0 ?"}}
    C -- "Jo" --> X["Alarm: gabim i të dhënave,<br/>nuk jepen sugjerime"]
    C -- "Po" --> D["4. Mbahen vetëm anëtarët me bilanc ≠ 0<br/>(m anëtarë)"]
    D --> E{{"5. m ≤ 12 ?"}}
    E -- "Po" --> F["6a. Programim dinamik mbi nënbashkësi:<br/>k = numri maksimal i grupeve me shumë zero"]
    E -- "Jo" --> G["6b. Një grup i vetëm (k = 1)"]
    F --> H["7. Në çdo grup: debitori më i madh<br/>paguan kreditorin më të madh"]
    G --> H
    H --> I["8. Dalja: m − k transferta (optimale kur m ≤ 12),<br/>përndryshe më së shumti m − 1"]
```

### Figura 7. Shpenzime të përbashkëta dhe shlyerja (diagram sekuence)
**Vendi:** seksioni 4.10.3.
**Titulli:** *Figura 7. Shpenzimi i përbashkët dhe shlyerja me konfirmim nga marrësi. Burimi: përpunim i autorit.*

![Figura 7](diagrams/png/07-shpenzime-te-perbashketa.png)

```mermaid
sequenceDiagram
    autonumber
    actor A as Anëtari A (pagoi faturën)
    participant U as Aplikacioni
    participant S as Shtresa e besuar (backend)
    actor B as Anëtari B (borxhli)

    A->>U: Shton shpenzimin (shuma, kush pagoi, metoda e ndarjes, pjesëmarrësit)
    U-->>A: Parashikim i ndarjes (vetëm informues)
    U->>S: Dërgon qëllimin e shpenzimit
    S->>S: Kontrollon lejet, anëtarët aktivë, kufijtë e shumës
    S->>S: Llogarit pjesët me metodën e mbetjeve më të mëdha
    Note over S,U: Kontroll: shuma e pjesëve = totali (në cent)
    S-->>U: Bilancet e reja dhe sugjerimet e shlyerjes
    B->>U: "Kam paguar" (para ose bankë, jashtë Kërko)
    U->>S: Regjistron pagesën
    S->>S: Kontrollon: shuma ≤ borxhi i B, ≤ kredia e A, pa mbipagesë me pagesat në pritje
    S-->>U: Statusi: NË PRITJE (bilancet nuk ndryshojnë)
    S-->>A: Njoftim në aplikacion: pagesë për konfirmim
    A->>U: Konfirmon marrjen
    U->>S: Konfirmim
    S->>S: Rivalidon shumën, ndryshon statusin në KONFIRMUAR
    S-->>U: Bilancet e përditësuara për të gjithë
    Note over A,B: Pagesat midis miqve regjistrohen nga njerëzit.<br/>Kërko nuk i lëviz dhe nuk i verifikon paratë
```

### Figura 8. Porta e drejtësisë para përdorimit të një rregulle ose modeli (diagram rrjedhe)
**Vendi:** seksioni 4.9.3.
**Titulli:** *Figura 8. Porta e drejtësisë për rregullat dhe modelet e rrezikut. Burimi: përpunim i autorit.*

![Figura 8](diagrams/png/08-porta-e-drejtesise.png)

```mermaid
flowchart TB
    P["Propozim i një rregulle ose modeli rreziku"] --> Q1{{"Përdor atribut të mbrojtur ose zëvendësues?<br/>(emri, gjuha, shkrimi, vendndodhja, pajisja, mosha)"}}
    Q1 -- "Po" --> R["Refuzo ose ridizajno<br/>me tregues sjelljeje<br/>(kthehu te propozimi)"]
    Q1 -- "Jo" --> Q2{{"Çdo vendim ka shpjegim<br/>të kuptueshëm?"}}
    Q2 -- "Jo" --> R
    Q2 -- "Po" --> T["Testim: normat e gabimit (të rreme pozitive<br/>dhe negative) sipas grupeve, ku është e ligjshme"]
    T --> Q3{{"Diferencë e papranueshme midis grupeve?"}}
    Q3 -- "Po" --> R
    Q3 -- "Jo" --> PL["Pilot me monitorim:<br/>shqyrtim njerëzor dhe e drejta e apelit"]
    PL --> Q4{{"Rishikim periodik: shfaqen diferenca?"}}
    Q4 -- "Po" --> S["Ndalo, rregullo ose ritrajno<br/>dhe dokumento ndryshimin"]
    Q4 -- "Jo" --> V["Vazhdo përdorimin me auditim të regjistruar"]
```

### Figura 9. Kufiri i besimit (diagram arkitekture)
**Vendi:** seksioni 4.5 (pas Figurës 2) ose 4.6 (Siguria).
**Titulli:** *Figura 9. Kufiri i besimit: pajisja e përdoruesit propozon synime, backend-i i besuar vendos statusin. Burimi: përpunim i autorit.*
**Teksti lidhës:** «Figura 9 e bën të dukshëm rregullin themelor: aplikacioni dhe shfletuesi nuk vendosin kurrë statusin e pagesës; sekretet dhe çelësat e shërbimit qëndrojnë vetëm në zonën e besuar.»

![Figura 9](diagrams/png/09-kufiri-i-besimit.png)

```mermaid
flowchart TB
    subgraph NB["Zona e pabesuar: pajisja e përdoruesit"]
        direction LR
        APP["Aplikacioni iOS"]
        WEB["Shfletuesi i paguesit"]
    end
    subgraph TR["Zona e besuar: backend-i i Kërko-s"]
        direction LR
        API["Funksionet e API-së<br/>validim, leje, kufij"]
        DB[("PostgreSQL: RLS, gjendje,<br/>ngjarje auditi vetëm shtim")]
        WH["Pika e njoftimeve<br/>verifikim i nënshkrimit"]
    end
    subgraph EX["Palët e jashtme"]
        direction LR
        PISP["PISP / ofruesi teknik"]
        BANK["Banka e paguesit<br/>SCA dhe ekzekutimi"]
    end
    APP -- "synime, jo vendime statusi" --> API
    WEB -- "zgjedh bankën" --> API
    API --> DB
    WH --> DB
    API -- "krijon inicim" --> PISP
    PISP -. "njoftim i nënshkruar" .-> WH
    WEB -. "autentikim te banka" .-> BANK
    BANK --- PISP
```

### Figura 10. Udhërrëfyesi i fazuar me porta vazhdimi dhe ndalimi (diagram rrjedhe)
**Vendi:** seksioni 5.3.
**Titulli:** *Figura 10. Udhërrëfyesi i fazuar me kriteret e vazhdimit dhe të ndalimit. Burimi: përpunim i autorit.*

![Figura 10](diagrams/png/10-udherrefyesi-i-fazuar.png)

```mermaid
flowchart TB
    F1["Faza 1: Validimi i problemit dhe i produktit<br/>(prototip pa pagesa reale)"] --> G1{{"Përdoruesit e preferojnë Kërko-n<br/>ndaj mesazhit manual?"}}
    G1 -- "Po" --> F2["Faza 2: Verifikimi me BQK-në dhe bankat"]
    F2 --> G2{{"Hartë reale integrimesh:<br/>të paktën një rrugë e provueshme?"}}
    G2 -- "Po" --> F3["Faza 3: Aplikimi dhe përgatitja operative"]
    F3 --> G3{{"Autorizimi dhe lejet<br/>janë marrë?"}}
    G3 -- "Po" --> F4["Faza 4: Pilot i kufizuar"]
    F4 --> G4{{"Siguria, kostoja dhe kërkesa<br/>janë të provuara?"}}
    G4 -- "Po" --> F5["Faza 5: Zgjerim<br/>(banka, API, raportim, TIPS-K)"]
    G1 -- "Jo" --> ALT["Alternativë: softuer për kërkesa dhe pajtim manual,<br/>pa u paraqitur si PISP"]
    G2 -- "Jo" --> ALT
    G3 -- "Jo" --> ALT
    G4 -- "Jo" --> ALT
```

### Figura 11. Kufizimi i shpejtësisë (token bucket)
**Vendi:** seksioni 4.10.7(a).
**Titulli:** *Figura 11. Logjika e kufizimit të shpejtësisë me token bucket. Burimi: përpunim i autorit.*

![Figura 11](diagrams/png/11-kufizimi-i-shpejtesise.png)

```mermaid
flowchart TB
    A["Kërkesë hyrëse (çelësi: IP dhe tokeni i kërkesës)"] --> B["Rimbush kovën:<br/>tokenë = min(kapaciteti, tokenë + (koha tani − koha e fundit) × norma)"]
    B --> C{{"tokenë ≥ 1 ?"}}
    C -- "Po" --> D["tokenë = tokenë − 1<br/>përpuno kërkesën"]
    C -- "Jo" --> E["Refuzo me 429 dhe Retry-After<br/>dhe regjistro për alarm"]
```

---

# F. Shtojca dhe shtesa të tjera

## F.1 Shtojca D. Lista e rishikimit të drejtësisë dhe aksesueshmërisë (para çdo pilot)

| # | Pyetja | Po / Jo / Nuk zbatohet | Dëshmia |
|---|---|---|---|
| 1 | A përdor ndonjë rregull ose model atribut të mbrojtur ose zëvendësues të tij (emër, gjuhë, shkrim, vendndodhje, pajisje, moshë, shtetësi)? | | |
| 2 | A kanë të gjithë përdoruesit të njëjtat kufij dhe tarifa? Çdo ndryshim ka arsye të shkruar dhe jodiskriminuese? | | |
| 3 | A ka çdo vendim automatik shpjegim të kuptueshëm për përdoruesin? | | |
| 4 | A ka shqyrtim njerëzor dhe rrugë apeli me afat përgjigjeje? | | |
| 5 | A janë testuar normat e gabimit (refuzime të gabuara dhe mashtrime të humbura) sipas grupeve, ose me testim kundërfaktik me emra të ndryshëm? | | |
| 6 | A funksionon aplikacioni plotësisht në shqip? A është përkthimi rishikuar nga folës amtare? | | |
| 7 | A janë kontrolluar VoiceOver, teksti shumë i madh, kontrasti dhe verbëria e ngjyrave në pajisje reale? | | |
| 8 | A kanë përdoruesit pa bankë të integruar ose pa email një rrugë alternative (p.sh. shlyerje me para të gatshme)? | | |
| 9 | A informohen anëtarët e grupit se bilancet janë të dukshme për të gjithë? | | |
| 10 | A ka «Raporto» dhe «Blloko» për kërkesa të dyshimta? | | |
| 11 | A ka politikë ruajtjeje, fshirje llogarie dhe njoftim privatësie në gjuhën e përdoruesit? | | |
| 12 | A është testuar produkti me përdorues të larmishëm (të moshuar, verbër, folës shqip dhe serbisht, pajisje të thjeshta)? | | |
| 13 | A ka kanal ankesash me afat përgjigjeje? | | |

## F.2 Shtojca E. Pseudokodi

**E.1 Ndarja me mbetjet më të mëdha (përqindje)**
```
Hyrje: T (cent, numër i plotë > 0), b[1..n] (pikë bazë, Σb = 10000, b_i ≥ 0)
Dalje: s[1..n] me Σs = T
për çdo i: s[i] ← ⌊T·b[i] / 10000⌋ ; ρ[i] ← (T·b[i]) mod 10000
R ← T − Σ s[i]                      // 0 ≤ R < n
rendit indekset sipas ρ zbritës, me barazim sipas identifikuesit
për j = 1..R: s[indeksi_j] ← s[indeksi_j] + 1
kthe s
```

**E.2 Bilancet dhe minimizimi i transfertave**
```
Hyrje: bilancet N[1..m] (jo-zero, Σ N = 0)
Dalje: lista e transfertave (debitor → kreditor, shumë)
nëse m ≤ 12:
    llogarit shuma[mask] = Σ N[i] për i në mask
    dp[0] ← 0
    për mask = 1..2^m − 1:
        dp[mask] ← max_{i ∈ mask} dp[mask \ {i}] + (shuma[mask] = 0 ? 1 : 0)
    rindërto një renditje optimale: nga mask = plot, zgjidh i me
        dp[mask \ {i}] + (shuma[mask] = 0 ? 1 : 0) = dp[mask]; hiq i
    ndaj renditjen e kundërt në grupe sa herë që shuma rrjedhëse = 0
ndryshe: një grup i vetëm
për çdo grup:
    kreditorët ← anëtarët me N > 0 (zbritës) ; debitorët ← anëtarët me N < 0 (sipas |N| zbritës)
    sa kohë të dy lista nuk janë bosh:
        x ← min(kreditori_parë, debitori_parë)
        shto transfertën (debitori_parë → kreditori_parë, x)
        zbrit x nga të dy; hiq atë që arriti 0
kthe të gjitha transfertat      // numri = m − k (m ≤ 12), ≤ m − 1 ndryshe
```

**E.3 Verifikimi i njoftimit**
```
Hyrje: trupi (bajtë të papërpunuar), titulli "t=<koha>,v1=<hex>", sekreti
nëse titulli mungon ose është i keq → 401
nëse |tani − koha| > 300 → 401
pritur ← HMAC-SHA256(sekreti, koha + "." + trupi)
nëse jo krahasim_kohe_konstante(pritur, v1) → 401
ngjarja ← analizo(trupi)
nëse ngjarja.id ekziston në (ofrues, id) → regjistro "dublikat", kthe 200
nëse ngjarja.shuma ≠ përpjekja.shuma ose monedha ≠ EUR → regjistro refuzim, kthe 200
ruaj (ofrues, id) ; nëse kalimi nuk lejohet → regjistro "shqyrtim manual", kthe 200
apliko kalimin, regjistro ngjarjen e statusit (në një transaksion), kthe 200
```

**E.4 Token bucket**
```
Gjendje: tokenë, koha_e_fundit (për çdo çelës)
kapaciteti C, norma r (tokenë/sekondë)
në çdo kërkesë:
    tani ← ora
    tokenë ← min(C, tokenë + (tani − koha_e_fundit)·r) ; koha_e_fundit ← tani
    nëse tokenë ≥ 1: tokenë ← tokenë − 1 ; lejo
    ndryshe: refuzo me 429 dhe Retry-After
```

## F.3 Rreshta shtesë për tabelën e treguesve (Shtojca B)

| Dimensioni | Treguesit (rreshta të rinj) |
|---|---|
| Përfshirja | Përqindja e përfundimit të pagesës sipas gjuhës së ndërfaqes dhe sipas llojit të pajisjes; përqindja e përdoruesve që e ndërrojnë gjuhën; kohët e përfundimit për përdorues me teknologji ndihmëse (VoiceOver, tekst i madh) |
| Drejtësia | Normat e refuzimeve të gabuara dhe të mashtrimeve të humbura sipas grupeve (ku lejohet ligjërisht), ose rezultate të testimit kundërfaktik me emra të ndryshëm; numri dhe rezultati i apeleve; koha e zgjidhjes së ankesave |
| Siguria e përdoruesit | Numri i raportimeve të kërkesave të dyshimta dhe i bllokimeve; koha e heqjes së një kërkese abuzive |

## F.4 Rekomandimi i tetë dhe fjali për Përfundime

**Rekomandimi i tetë** (shto në 5.2): *Rekomandimi i tetë është që etika, drejtësia dhe përfshirja të trajtohen si kërkesa të produktit që në fazën e dizajnit: rregulla rreziku të njëjta për të gjithë dhe pa tipare që veprojnë si zëvendësues të atributeve të mbrojtura, shqyrtim njerëzor dhe apel për çdo vendim të automatizuar, ndërfaqe në shqip dhe në gjuhët e tjera zyrtare, aksesueshmëri e testuar në pajisje dhe testim me përdorues të larmishëm para çdo pilot.*

**Fjali për 5.1:** *Verifikimi teknik i prototipit tregon se rregullat financiare themelore (ndarja pa humbje cent, bilancet me shumë zero, minimizimi i transfertave, verifikimi i njoftimeve dhe kontrolli i gjendjeve) mund të zbatohen në mënyrë korrekte dhe të testueshme; megjithatë, ai nuk provon pranimin nga përdoruesit, mbulimin bankar ose pajtueshmërinë rregullatore.*

**Fjali për Abstrakt (opsionale):** *Studimi trajton gjithashtu dimensionet etike të shërbimit, përfshirë drejtësinë e rregullave të rrezikut, përfshirjen gjuhësore dhe aksesueshmërinë.*

**Rreziku i nëntë për 4.8:** *Rreziku i nëntë është diskriminimi ose përjashtimi në praktikë nga rregulla rreziku, gjuha, aksesueshmëria ose kërkesa për llogari bankare. Masa zbutëse është porta e drejtësisë (Figura 8), lista e rishikimit (Shtojca D), lokalizimi dhe testimi me përdorues të larmishëm.*

---

# G. Referencat e reja (APA, në rend alfabetik)

> **† = nuk u verifikua online gjatë përgatitjes; vjen nga njohuria e autorit. Kontrollo volumin, faqet dhe DOI-n para dorëzimit.** Të pamarkuarat u kontrolluan online më 11 nëntor 2026.

Balinski, M. L., & Young, H. P. (1982). *Fair representation: Meeting the ideal of one man, one vote*. Yale University Press. †

Barocas, S., & Selbst, A. D. (2016). Big data's disparate impact. *California Law Review, 104*(3), 671–732. †

Chen, T., & Guestrin, C. (2016). XGBoost: A scalable tree boosting system. *Proceedings of the 22nd ACM SIGKDD International Conference on Knowledge Discovery and Data Mining*, 785–794. https://doi.org/10.1145/2939672.2939785 †

European Parliament and Council. (2019). *Directive (EU) 2019/882 on the accessibility requirements for products and services (European Accessibility Act)*. Official Journal of the European Union, L 151. †

Euro Retail Payments Board. (n.d.). *Recommendations for fostering accessibility to electronic retail payments*. European Central Bank. https://www.ecb.europa.eu/paym/groups/erpb/shared/pdf/24th-ERPB-meeting/Recommendations_for_fostering_accessibility_to_electronic_retail_payments.pdf *(data e botimit për t'u plotësuar)*

Hardt, M., Price, E., & Srebro, N. (2016). Equality of opportunity in supervised learning. *Advances in Neural Information Processing Systems, 29*. †

Kamalaruban, P., Pi, Y., Burrell, S., Drage, E., Skalski, P., Wong, J., & Sutton, D. (2024). *Evaluating fairness in transaction fraud models: Fairness metrics, bias audits, and challenges* (arXiv:2409.04373). https://arxiv.org/abs/2409.04373

Krawczyk, H., Bellare, M., & Canetti, R. (1997). *HMAC: Keyed-hashing for message authentication* (RFC 2104). Internet Engineering Task Force. †

Kushtetuta e Republikës së Kosovës. (2008). Neni 5 dhe neni 24. †

Levenshtein, V. I. (1966). Binary codes capable of correcting deletions, insertions, and reversals. *Soviet Physics Doklady, 10*(8), 707–710. †

Liu, F. T., Ting, K. M., & Zhou, Z.-H. (2008). Isolation forest. *Proceedings of the 2008 IEEE International Conference on Data Mining*, 413–422. https://doi.org/10.1109/ICDM.2008.17 †

Mehrabi, N., Morstatter, F., Saxena, N., Lerman, K., & Galstyan, A. (2021). A survey on bias and fairness in machine learning. *ACM Computing Surveys, 54*(6), Article 115. https://doi.org/10.1145/3457607 †

Pombal, J., Cruz, A. F., Bravo, J., Saleiro, P., Figueiredo, M. A. T., & Bizarro, P. (2022). *Understanding unfairness in fraud detection through model and data bias interactions* (arXiv:2207.06273). https://arxiv.org/abs/2207.06273

Qeveria e Republikës së Kosovës, Zyra e Kryeministrit. (2023). *Report on ex-post evaluation of Law No. 05/L-021 on Protection from Discrimination*. https://kryeministri.rks-gov.net/wp-content/uploads/2023/09/ENG-Report-on-Ex-Post-evaluation-of-Law-No.-05L-021-on-Protection-from-Discrimination.pdf *(Ligji vetë: Gazeta Zyrtare e Republikës së Kosovës, 26 qershor 2015; cito tekstin zyrtar nëse e disponon.)*

Tanenbaum, A. S., & Wetherall, D. J. (2011). *Computer networks* (5th ed.). Prentice Hall. †

Verhoeff, T. (2004). Settling multiple debts efficiently: An invitation to computing science. *Informatics in Education, 3*(1), 105–126. https://doi.org/10.15388/infedu.2004.08

*(Republic of Kosovo, 2019, Ligji nr. 06/L-082 për mbrojtjen e të dhënave personale, është tashmë në listën e referencave të punimit.)*

---

# H. Shënime për autorin (lexo para se ta futësh)

1. **Verifikimi i burimeve.** Të pamarkuarat në §G u kontrolluan online (autorët, titujt, vitet, DOI-t). Ato me † nuk u kontrolluan; kontrolloji. Pretendimet ligjore për Ligjin 05/L-021 vijnë nga raporti i Qeverisë i vlerësimit ex-post; citoje tekstin zyrtar po ta gjesh. Gjuhët zyrtare sipas nenit 5 të Kushtetutës (†) duhen kontrolluar te teksti zyrtar.
2. **Nuk është këshillë ligjore.** Pjesët mbi mbrojtjen nga diskriminimi, aksesueshmërinë (Akti Evropian) dhe shtrirjen e tyre për Kërko-n janë të shënuara si çështje për opinion ligjor.
3. **Përputhja me seksionin 3.2.** Punimi thotë aktualisht se nuk ka eksperimente me prototip. Seksioni 3.6 shton verifikim teknik (jo studim me përdorues); përditëso 3.2 dhe Abstraktin në përputhje, ose lëre 3.6 jashtë.
4. **Çfarë është e vërtetuar dhe çfarë jo.** Numrat në Tabelën 6 janë nga testet reale të prototipit (11 nëntor 2026). Ato nuk provojnë pranim nga përdoruesit, mbulim bankar ose pajtueshmëri rregullatore, dhe prototipi nuk është provuar në pajisje fizike.
5. **Gjuha.** Teksti është drafti im në shqip; lexoje dhe përshtate terminologjinë me punimin (p.sh. «ofrues pagese», «shlyerje», «pajtim»). Përkthimi i aplikacionit në shqip është po ashtu draft.
6. **Gjatësia.** Nëse faqet janë të kufizuara, mund të heqësh 4.10.7 (algoritmet e propozuara), 4.9.5–4.9.6 ose Shtojcën E, pa humbur argumentin kryesor. Figurat më të rëndësishme janë 3, 5, 6 dhe 9.
7. **Rigjenerimi i imazheve.** Ndrysho skedarët `diagrams/*.mmd` dhe ekzekuto komandën e dhënë në fillim të §E.
