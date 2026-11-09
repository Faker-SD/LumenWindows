// Half of the station list in stations.dart, split only to keep files short.
// call|network|city|state|brands, as stations.dart describes.

const stationRowsB = '''
WMTV|nbc|Madison|WI|nbc 15 madison
WMSN|fox|Madison|WI|fox 47 madison
WBAY|abc|Green Bay|WI|wbay
WFRV|cbs|Green Bay|WI|wfrv
WGBA|nbc|Green Bay|WI|nbc 26 green bay
WLUK|fox|Green Bay|WI|fox 11 green bay
WHTM|abc|Harrisburg|PA|abc27
WHP|cbs|Harrisburg|PA|cbs 21 harrisburg
WGAL|nbc|Lancaster|PA|wgal
WPMT|fox|York|PA|fox 43 harrisburg
WNEP|abc|Scranton|PA|wnep
WYOU|cbs|Scranton|PA|wyou
WBRE|nbc|Wilkes-Barre|PA|wbre
WOLF|fox|Scranton|PA|fox 56 scranton
WEAR|abc|Pensacola|FL|wear
WKRG|cbs|Mobile|AL|wkrg
WPMI|nbc|Mobile|AL|wpmi
WALA|fox|Mobile|AL|fox 10 mobile
WAPT|abc|Jackson|MS|wapt
WJTV|cbs|Jackson|MS|wjtv
WLBT|nbc|Jackson|MS|wlbt
WDBD|fox|Jackson|MS|fox 40 jackson
WBRZ|abc|Baton Rouge|LA|wbrz
WAFB|cbs|Baton Rouge|LA|wafb
WVLA|nbc|Baton Rouge|LA|nbc 33 baton rouge
WGMB|fox|Baton Rouge|LA|fox 44 baton rouge
WTVQ|abc|Lexington|KY|wtvq
WKYT|cbs|Lexington|KY|wkyt
WLEX|nbc|Lexington|KY|lex 18
WDKY|fox|Lexington|KY|fox 56 lexington
KRDO|abc|Colorado Springs|CO|krdo
KKTV|cbs|Colorado Springs|CO|kktv
KOAA|nbc|Pueblo|CO|koaa
KXRM|fox|Colorado Springs|CO|fox 21 colorado
WTVC|abc|Chattanooga|TN|wtvc
WDEF|cbs|Chattanooga|TN|wdef
WRCB|nbc|Chattanooga|TN|wrcb
WDSI|fox|Chattanooga|TN|fox 61 chattanooga
WJCL|abc|Savannah|GA|wjcl
WTOC|cbs|Savannah|GA|wtoc
WSAV|nbc|Savannah|GA|wsav
WTGS|fox|Savannah|GA|fox 28 savannah
KTBS|abc|Shreveport|LA|ktbs
KSLA|cbs|Shreveport|LA|ksla
KTAL|nbc|Shreveport|LA|ktal
KMSS|fox|Shreveport|LA|fox 33 shreveport
WZVN|abc|Fort Myers|FL|abc7 southwest florida
WINK|cbs|Fort Myers|FL|wink news
WBBH|nbc|Fort Myers|FL|nbc2 fort myers
WFTX|fox|Cape Coral|FL|fox 4 southwest florida
WPBF|abc|West Palm Beach|FL|wpbf
WPEC|cbs|West Palm Beach|FL|cbs12
WPTV|nbc|West Palm Beach|FL|wptv
WFLX|fox|West Palm Beach|FL|fox 29 west palm beach
KIII|abc|Corpus Christi|TX|kiii
KZTV|cbs|Corpus Christi|TX|kztv
KRIS|nbc|Corpus Christi|TX|kris 6
KORO|univision|Corpus Christi|TX|
KRGV|abc|McAllen|TX|krgv
KVEO|nbc|Brownsville|TX|kveo
KNVO|univision|McAllen|TX|
KTLM|telemundo|Rio Grande City|TX|
KAMC|abc|Lubbock|TX|kamc
KLBK|cbs|Lubbock|TX|klbk
KCBD|nbc|Lubbock|TX|kcbd
KJTV|fox|Lubbock|TX|fox 34 lubbock
KVII|abc|Amarillo|TX|kvii
KFDA|cbs|Amarillo|TX|kfda
KAMR|nbc|Amarillo|TX|kamr
KCIT|fox|Amarillo|TX|
KXXV|abc|Waco|TX|kxxv
KWTX|cbs|Waco|TX|kwtx
KCEN|nbc|Temple|TX|kcen
KWKT|fox|Waco|TX|
WTXL|abc|Tallahassee|FL|wtxl
WCTV|cbs|Tallahassee|FL|wctv
WTWC|nbc|Tallahassee|FL|
KSPR|abc|Springfield|MO|kspr
KOLR|cbs|Springfield|MO|kolr
KYTV|nbc|Springfield|MO|ky3
WAAY|abc|Huntsville|AL|waay
WHNT|cbs|Huntsville|AL|whnt
WAFF|nbc|Huntsville|AL|waff
WZDX|fox|Huntsville|AL|fox 54 huntsville
WSET|abc|Lynchburg|VA|wset
WDBJ|cbs|Roanoke|VA|wdbj
WSLS|nbc|Roanoke|VA|wsls
WFXR|fox|Roanoke|VA|wfxr
WMTW|abc|Portland|ME|wmtw
WGME|cbs|Portland|ME|wgme
WCSH|nbc|Portland|ME|wcsh
WPFO|fox|Portland|ME|fox 23 maine
WVNY|abc|Burlington|VT|wvny
WCAX|cbs|Burlington|VT|wcax
WPTZ|nbc|Plattsburgh|NY|wptz
WFFF|fox|Burlington|VT|fox 44 burlington
WFMY|cbs|Greensboro|NC|wfmy
WXII|nbc|Winston-Salem|NC|wxii
WGHP|fox|High Point|NC|fox 8 greensboro
WXLV|abc|Winston-Salem|NC|
WJHL|cbs|Johnson City|TN|wjhl
WSAZ|nbc|Huntington|WV|wsaz
WOWK|cbs|Huntington|WV|
WCHS|abc|Charleston|WV|
WVAH|fox|Charleston|WV|
WIS|nbc|Columbia|SC|
WLTX|cbs|Columbia|SC|wltx
WOLO|abc|Columbia|SC|
WACH|fox|Columbia|SC|
WPSD|nbc|Paducah|KY|wpsd
KFVS|cbs|Cape Girardeau|MO|kfvs
KBSI|fox|Cape Girardeau|MO|
WCIA|cbs|Champaign|IL|wcia
WAND|nbc|Decatur|IL|wand
WICS|abc|Springfield|IL|
WRSP|fox|Springfield|IL|
KCRG|abc|Cedar Rapids|IA|kcrg
KGAN|cbs|Cedar Rapids|IA|
KWWL|nbc|Waterloo|IA|kwwl
KFXA|fox|Cedar Rapids|IA|
WSBT|cbs|South Bend|IN|wsbt
WNDU|nbc|South Bend|IN|wndu
WBND|abc|South Bend|IN|
WJAC|nbc|Johnstown|PA|wjac
WTAJ|cbs|Altoona|PA|wtaj
WATM|abc|Altoona|PA|
WWCP|fox|Johnstown|PA|
WJRT|abc|Flint|MI|wjrt
WNEM|cbs|Bay City|MI|wnem
WEYI|nbc|Saginaw|MI|
WSMH|fox|Flint|MI|
WEHT|abc|Evansville|IN|
WFIE|nbc|Evansville|IN|
WEVV|cbs|Evansville|IN|
WANE|cbs|Fort Wayne|IN|
WPTA|abc|Fort Wayne|IN|
WFFT|fox|Fort Wayne|IN|
WQAD|abc|Moline|IL|wqad
WHBF|cbs|Rock Island|IL|
KWQC|nbc|Davenport|IA|kwqc
KLJB|fox|Davenport|IA|
WMAZ|cbs|Macon|GA|wmaz
WGXA|fox|Macon|GA|
WMGT|nbc|Macon|GA|
WSFA|nbc|Montgomery|AL|wsfa
WNCF|abc|Montgomery|AL|
WCOV|fox|Montgomery|AL|
WBTW|cbs|Florence|SC|wbtw
WPDE|abc|Florence|SC|wpde
WMBF|nbc|Myrtle Beach|SC|wmbf
WFXB|fox|Myrtle Beach|SC|
WJBF|abc|Augusta|GA|wjbf
WRDW|cbs|Augusta|GA|wrdw
WFXG|fox|Augusta|GA|
WNCT|cbs|Greenville|NC|wnct
WCTI|abc|New Bern|NC|wcti
WYDO|fox|Greenville|NC|
WEEK|nbc|Peoria|IL|
WMBD|cbs|Peoria|IL|wmbd
WYZZ|fox|Bloomington|IL|
KFSM|cbs|Fort Smith|AR|kfsm
KHBS|abc|Fort Smith|AR|
KFTA|fox|Fort Smith|AR|
WLNS|cbs|Lansing|MI|wlns
WSYM|fox|Lansing|MI|
KATC|abc|Lafayette|LA|katc
KLFY|cbs|Lafayette|LA|klfy
KLAF|nbc|Lafayette|LA|
KADN|fox|Lafayette|LA|
KLTV|abc|Tyler|TX|kltv
KYTX|cbs|Nacogdoches|TX|
KFXK|fox|Longview|TX|
KTTC|nbc|Rochester|MN|kttc
KXLT|fox|Rochester|MN|
KAAL|abc|Austin|MN|
KIMT|cbs|Mason City|IA|kimt
KTIV|nbc|Sioux City|IA|ktiv
KCAU|abc|Sioux City|IA|
KPTH|fox|Sioux City|IA|
KOLN|cbs|Lincoln|NE|koln
KLKN|abc|Lincoln|NE|
KFXL|fox|Lincoln|NE|
WKBT|cbs|La Crosse|WI|
WXOW|abc|La Crosse|WI|wxow
WLAX|fox|La Crosse|WI|
WEAU|nbc|Eau Claire|WI|weau
WSAW|cbs|Wausau|WI|wsaw
WAOW|abc|Wausau|WI|waow
WJFW|nbc|Rhinelander|WI|
WREX|nbc|Rockford|IL|wrex
WTVO|abc|Rockford|IL|
WQRF|fox|Rockford|IL|
WWAY|abc|Wilmington|NC|wway
WECT|nbc|Wilmington|NC|wect
WSFX|fox|Wilmington|NC|
WICU|nbc|Erie|PA|wicu
WJET|abc|Erie|PA|wjet
WSEE|cbs|Erie|PA|
WFXP|fox|Erie|PA|
WFMJ|nbc|Youngstown|OH|wfmj
WKBN|cbs|Youngstown|OH|wkbn
WYTV|abc|Youngstown|OH|
KELO|cbs|Sioux Falls|SD|kelo,keloland
KSFY|abc|Sioux Falls|SD|ksfy
WDAY|abc|Fargo|ND|wday
KVLY|nbc|Fargo|ND|kvly
KVRR|fox|Fargo|ND|
KSNT|nbc|Topeka|KS|
WIBW|cbs|Topeka|KS|wibw
KTKA|abc|Topeka|KS|
KODE|abc|Joplin|MO|
KSNF|nbc|Joplin|MO|
KOAM|cbs|Pittsburg|KS|koam
KFJX|fox|Pittsburg|KS|
KOMU|nbc|Columbia|MO|komu
KRCG|cbs|Jefferson City|MO|krcg
KMIZ|abc|Columbia|MO|
WALB|nbc|Albany|GA|walb
WFXL|fox|Albany|GA|
WRBL|cbs|Columbus|GA|wrbl
WTVM|abc|Columbus|GA|wtvm
WLTZ|nbc|Columbus|GA|
WXTX|fox|Columbus|GA|
WTVA|nbc|Tupelo|MS|wtva
WCBI|cbs|Columbus|MS|wcbi
WDAM|nbc|Laurel|MS|wdam
WTOK|abc|Meridian|MS|wtok
WMDN|cbs|Meridian|MS|
WLOX|abc|Biloxi|MS|wlox
WABG|abc|Greenwood|MS|
KAIT|abc|Jonesboro|AR|kait,region 8
WJHG|nbc|Panama City|FL|wjhg
WMBB|abc|Panama City|FL|wmbb
WPGX|fox|Panama City|FL|
WCJB|abc|Gainesville|FL|wcjb
WTVY|cbs|Dothan|AL|wtvy
WDHN|abc|Dothan|AL|wdhn
WBNG|cbs|Binghamton|NY|wbng
WBGH|nbc|Binghamton|NY|
WIVT|abc|Binghamton|NY|
WICZ|fox|Binghamton|NY|
WKTV|nbc|Utica|NY|wktv
WUTR|abc|Utica|NY|
WFXV|fox|Utica|NY|
WWTI|abc|Watertown|NY|
WETM|nbc|Elmira|NY|wetm
WENY|abc|Elmira|NY|weny
WABI|cbs|Bangor|ME|wabi
WLBZ|nbc|Bangor|ME|wlbz
WVII|abc|Bangor|ME|
WAGM|cbs|Presque Isle|ME|wagm
WBOC|cbs|Salisbury|MD|wboc
WMDT|abc|Salisbury|MD|wmdt
WHSV|abc|Harrisonburg|VA|whsv
WVIR|nbc|Charlottesville|VA|wvir
WCAV|cbs|Charlottesville|VA|
WTRF|cbs|Wheeling|WV|wtrf
WTOV|nbc|Steubenville|OH|wtov
WBOY|nbc|Clarksburg|WV|wboy
WVVA|nbc|Bluefield|WV|wvva
WTAP|nbc|Parkersburg|WV|wtap
WLIO|nbc|Lima|OH|wlio
WHIZ|nbc|Zanesville|OH|whiz
WPBN|nbc|Traverse City|MI|
WGTU|abc|Traverse City|MI|
WLUC|nbc|Marquette|MI|wluc
WBKB|cbs|Alpena|MI|wbkb
WLFI|cbs|Lafayette|IN|wlfi
WTHI|cbs|Terre Haute|IN|wthi
WTWO|nbc|Terre Haute|IN|
WGEM|nbc|Quincy|IL|wgem
KQTV|abc|St. Joseph|MO|kqtv
WBKO|abc|Bowling Green|KY|wbko
WBBJ|abc|Jackson|TN|wbbj
KPLC|nbc|Lake Charles|LA|kplc
KVHP|fox|Lake Charles|LA|
KNOE|cbs|Monroe|LA|knoe
KALB|nbc|Alexandria|LA|kalb
KLAX|abc|Alexandria|LA|
KBMT|abc|Beaumont|TX|
KFDM|cbs|Beaumont|TX|kfdm
KMID|abc|Midland|TX|
KOSA|cbs|Odessa|TX|kosa
KWES|nbc|Odessa|TX|newswest 9
KPEJ|fox|Odessa|TX|
KTAB|cbs|Abilene|TX|
KRBC|nbc|Abilene|TX|
KXVA|fox|Abilene|TX|
KLST|cbs|San Angelo|TX|
KSAN|nbc|San Angelo|TX|
KIDY|fox|San Angelo|TX|
KFDX|nbc|Wichita Falls|TX|
KAUZ|cbs|Wichita Falls|TX|
KJTL|fox|Wichita Falls|TX|
KSWO|abc|Lawton|OK|kswo
KGNS|nbc|Laredo|TX|kgns
KBTX|cbs|Bryan|TX|kbtx
KAVU|abc|Victoria|TX|
KXII|cbs|Sherman|TX|kxii
KIMA|cbs|Yakima|WA|kima
KNDO|nbc|Yakima|WA|
KAPP|abc|Yakima|WA|
KCYU|fox|Yakima|WA|
KEPR|cbs|Pasco|WA|kepr
KNDU|nbc|Richland|WA|
KVEW|abc|Kennewick|WA|
KTVL|cbs|Medford|OR|
KDRV|abc|Medford|OR|kdrv
KOBI|nbc|Medford|OR|kobi
KMVU|fox|Medford|OR|
KVAL|cbs|Eugene|OR|kval
KEZI|abc|Eugene|OR|kezi
KMTR|nbc|Eugene|OR|
KLSR|fox|Eugene|OR|
KTVZ|nbc|Bend|OR|ktvz
KERO|abc|Bakersfield|CA|23abc
KBAK|cbs|Bakersfield|CA|
KGET|nbc|Bakersfield|CA|kget
KBFX|fox|Bakersfield|CA|
KEYT|abc|Santa Barbara|CA|keyt
KSBY|nbc|San Luis Obispo|CA|ksby
KSBW|nbc|Salinas|CA|ksbw
KION|cbs|Monterey|CA|kion
KHSL|cbs|Chico|CA|
KNVN|nbc|Chico|CA|
KRCR|abc|Redding|CA|krcr
KIEM|nbc|Eureka|CA|
KESQ|abc|Palm Springs|CA|kesq
KMIR|nbc|Palm Springs|CA|
KTVQ|cbs|Billings|MT|ktvq
KULR|nbc|Billings|MT|kulr
KSVI|abc|Billings|MT|
KPAX|cbs|Missoula|MT|kpax
KECI|nbc|Missoula|MT|
KTMF|abc|Missoula|MT|
KRTV|cbs|Great Falls|MT|krtv
KFBB|abc|Great Falls|MT|kfbb
KXLF|cbs|Butte|MT|kxlf
KTVH|nbc|Helena|MT|ktvh
KIDK|cbs|Idaho Falls|ID|
KIFI|abc|Idaho Falls|ID|
KPVI|nbc|Pocatello|ID|
KMVT|cbs|Twin Falls|ID|kmvt
KCWY|nbc|Casper|WY|
KGWC|cbs|Casper|WY|
KGWN|cbs|Cheyenne|WY|
KKCO|nbc|Grand Junction|CO|kkco
KREX|cbs|Grand Junction|CO|krex
KJCT|abc|Grand Junction|CO|
KOTA|abc|Rapid City|SD|kota
KEVN|fox|Rapid City|SD|
KNBN|nbc|Rapid City|SD|
KFYR|nbc|Bismarck|ND|kfyr
KXMB|cbs|Bismarck|ND|
KBMY|abc|Bismarck|ND|
KNDX|fox|Bismarck|ND|
KMOT|nbc|Minot|ND|
KXMC|cbs|Minot|ND|
KBJR|nbc|Superior|WI|
WDIO|abc|Duluth|MN|wdio
KQDS|fox|Duluth|MN|
KEYC|cbs|Mankato|MN|keyc
KTUU|nbc|Anchorage|AK|ktuu
KYUR|abc|Anchorage|AK|
KTBY|fox|Anchorage|AK|
KTVF|nbc|Fairbanks|AK|
KATN|abc|Fairbanks|AK|
''';
