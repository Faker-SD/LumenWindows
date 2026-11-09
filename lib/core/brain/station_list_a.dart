// Half of the station list in stations.dart, split only to keep files short.
// call|network|city|state|brands, as stations.dart describes.

const stationRowsA = '''
WABC|abc|New York|NY|abc7 new york,abc7ny,abc 7 ny,abc 7 new york
WCBS|cbs|New York|NY|cbs new york,cbs 2 new york,cbs2 new york
WNBC|nbc|New York|NY|nbc new york,nbc 4 new york,nbc4 new york
WNYW|fox|New York|NY|fox 5 new york,fox 5 ny,fox5 ny,fox5 new york
WPIX|cw|New York|NY|pix11,pix 11
WWOR|mynetwork|Secaucus|NJ|my9 new york
WNET|pbs|New York|NY|thirteen wnet
WXTV|univision|New York|NY|univision 41 new york
WNJU|telemundo|New York|NY|telemundo 47
KABC|abc|Los Angeles|CA|abc7 los angeles,abc 7 los angeles,abc7 la,abc 7 la
KCBS|cbs|Los Angeles|CA|cbs los angeles,cbs 2 los angeles,cbs la
KNBC|nbc|Los Angeles|CA|nbc los angeles,nbc 4 los angeles,nbc4 la,nbc la
KTTV|fox|Los Angeles|CA|fox 11 los angeles,fox 11 la,fox11 la
KTLA|cw|Los Angeles|CA|ktla 5
KCAL|ind|Los Angeles|CA|kcal 9,kcal news
KCOP|mynetwork|Los Angeles|CA|
KOCE|pbs|Los Angeles|CA|pbs socal
KMEX|univision|Los Angeles|CA|univision 34
KVEA|telemundo|Los Angeles|CA|telemundo 52
WLS|abc|Chicago|IL|abc7 chicago,abc 7 chicago
WBBM|cbs|Chicago|IL|cbs chicago,cbs 2 chicago
WMAQ|nbc|Chicago|IL|nbc chicago,nbc 5 chicago
WFLD|fox|Chicago|IL|fox 32 chicago,fox32 chicago
WGN|cw|Chicago|IL|wgn 9
WPWR|mynetwork|Chicago|IL|my50 chicago
WTTW|pbs|Chicago|IL|wttw
WGBO|univision|Chicago|IL|univision chicago
WSNS|telemundo|Chicago|IL|telemundo chicago
WPVI|abc|Philadelphia|PA|6abc,6 abc
KYW|cbs|Philadelphia|PA|cbs philadelphia,cbs 3 philadelphia,cbs3 philadelphia
WCAU|nbc|Philadelphia|PA|nbc10 philadelphia,nbc 10 philadelphia,nbc philadelphia
WTXF|fox|Philadelphia|PA|fox 29 philadelphia,fox29
WPHL|ind|Philadelphia|PA|phl17,phl 17
WHYY|pbs|Philadelphia|PA|whyy
WFAA|abc|Dallas|TX|wfaa
KTVT|cbs|Fort Worth|TX|cbs news texas,cbs 11 dallas,cbs11
KXAS|nbc|Fort Worth|TX|nbc dfw,nbc 5 dfw,nbc 5 dallas
KDFW|fox|Dallas|TX|fox 4 dallas,fox 4 dfw,fox4 dfw
KDAF|cw|Dallas|TX|cw33
KTXA|ind|Fort Worth|TX|txa 21
KERA|pbs|Dallas|TX|kera
KUVN|univision|Dallas|TX|univision 23 dallas
KXTX|telemundo|Dallas|TX|telemundo dallas
KTRK|abc|Houston|TX|abc13,abc 13 houston
KHOU|cbs|Houston|TX|khou 11
KPRC|nbc|Houston|TX|kprc 2,click2houston
KRIV|fox|Houston|TX|fox 26 houston
KIAH|cw|Houston|TX|cw39
KUHT|pbs|Houston|TX|houston public media
KXLN|univision|Houston|TX|univision 45
KTMD|telemundo|Houston|TX|telemundo houston
WSB|abc|Atlanta|GA|wsb tv,channel 2 action news
WANF|cbs|Atlanta|GA|atlanta news first
WXIA|nbc|Atlanta|GA|11alive,11 alive
WAGA|fox|Atlanta|GA|fox 5 atlanta
WATL|mynetwork|Atlanta|GA|
WJLA|abc|Washington|DC|7news dc,abc7 dc,abc 7 dc
WUSA|cbs|Washington|DC|wusa9,wusa 9
WRC|nbc|Washington|DC|nbc washington,nbc4 washington,nbc 4 washington
WTTG|fox|Washington|DC|fox 5 dc,fox5 dc
WDCW|cw|Washington|DC|dc50
WETA|pbs|Washington|DC|weta
WZDC|telemundo|Washington|DC|telemundo 44
WCVB|abc|Boston|MA|wcvb
WBZ|cbs|Boston|MA|wbz 4,cbs boston
WBTS|nbc|Boston|MA|nbc boston,nbc10 boston
WFXT|fox|Boston|MA|boston 25,fox 25 boston
WLVI|cw|Boston|MA|cw56
WGBH|pbs|Boston|MA|gbh
WUNI|univision|Boston|MA|
WNEU|telemundo|Boston|MA|telemundo boston
KGO|abc|San Francisco|CA|abc7 bay area,abc 7 bay area,abc7 san francisco,abc 7 san francisco,abc7 news bay area
KPIX|cbs|San Francisco|CA|kpix 5,cbs bay area,cbs news bay area,cbs sf
KNTV|nbc|San Jose|CA|nbc bay area,nbc 11 bay area
KTVU|fox|Oakland|CA|ktvu,fox 2 bay area,fox 2 san francisco
KBCW|ind|San Francisco|CA|kpix plus
KRON|cw|San Francisco|CA|kron 4,kron4
KQED|pbs|San Francisco|CA|kqed
KDTV|univision|San Francisco|CA|univision 14
KSTS|telemundo|San Jose|CA|telemundo 48
KNXV|abc|Phoenix|AZ|abc15 arizona,abc 15 arizona,abc15 phoenix
KPHO|cbs|Phoenix|AZ|cbs 5 arizona,cbs5 az
KPNX|nbc|Phoenix|AZ|12news,12 news phoenix
KSAZ|fox|Phoenix|AZ|fox 10 phoenix
KTVK|ind|Phoenix|AZ|3tv phoenix,azfamily
KAET|pbs|Phoenix|AZ|arizona pbs
KTVW|univision|Phoenix|AZ|univision arizona
KTAZ|telemundo|Phoenix|AZ|telemundo arizona
KOMO|abc|Seattle|WA|komo 4,komo news
KIRO|cbs|Seattle|WA|kiro 7
KING|nbc|Seattle|WA|king 5
KCPQ|fox|Seattle|WA|fox 13 seattle,q13
KCTS|pbs|Seattle|WA|cascade pbs
WXYZ|abc|Detroit|MI|wxyz,7 action news detroit
WWJ|cbs|Detroit|MI|cbs detroit,wwj 62
WDIV|nbc|Detroit|MI|local 4 detroit,clickondetroit
WJBK|fox|Detroit|MI|fox 2 detroit
WTVS|pbs|Detroit|MI|detroit pbs
KSTP|abc|Minneapolis|MN|kstp 5
WCCO|cbs|Minneapolis|MN|wcco
KARE|nbc|Minneapolis|MN|kare 11,kare11
KMSP|fox|Minneapolis|MN|fox 9 minneapolis,fox 9 twin cities
WUCW|cw|Minneapolis|MN|
KTCA|pbs|St. Paul|MN|tpt
WFTS|abc|Tampa|FL|abc action news tampa
WTSP|cbs|St. Petersburg|FL|10 tampa bay
WFLA|nbc|Tampa|FL|wfla
WTVT|fox|Tampa|FL|fox 13 tampa,fox 13 tampa bay
WTOG|cw|St. Petersburg|FL|cw44
WEDU|pbs|Tampa|FL|wedu
WPLG|abc|Miami|FL|local 10 miami,wplg
WFOR|cbs|Miami|FL|cbs miami,cbs 4 miami
WTVJ|nbc|Miami|FL|nbc 6 miami,nbc 6 south florida,nbc miami
WSVN|fox|Miami|FL|wsvn,7 news miami
WSFL|cw|Miami|FL|cw39 south florida
WPBT|pbs|Miami|FL|wpbt
WLTV|univision|Miami|FL|univision 23 miami
WSCV|telemundo|Miami|FL|telemundo 51
KMGH|abc|Denver|CO|denver7,denver 7
KCNC|cbs|Denver|CO|cbs colorado,cbs 4 denver
KUSA|nbc|Denver|CO|9news denver,9 news denver
KDVR|fox|Denver|CO|fox 31 denver,fox31 denver
KWGN|cw|Denver|CO|
KRMA|pbs|Denver|CO|rocky mountain pbs
KDEN|telemundo|Denver|CO|telemundo denver
WFTV|abc|Orlando|FL|wftv
WKMG|cbs|Orlando|FL|news 6 orlando,clickorlando
WESH|nbc|Orlando|FL|wesh
WOFL|fox|Orlando|FL|fox 35 orlando
WKCF|cw|Orlando|FL|cw18 orlando
WEWS|abc|Cleveland|OH|news 5 cleveland,wews
WOIO|cbs|Cleveland|OH|19 news cleveland
WKYC|nbc|Cleveland|OH|wkyc,3news cleveland
WJW|fox|Cleveland|OH|fox 8 cleveland
WVIZ|pbs|Cleveland|OH|ideastream
KXTV|abc|Sacramento|CA|abc10 sacramento,abc 10 sacramento
KOVR|cbs|Sacramento|CA|cbs sacramento,cbs 13 sacramento
KCRA|nbc|Sacramento|CA|kcra 3,kcra
KTXL|fox|Sacramento|CA|fox 40 sacramento,fox40
KVIE|pbs|Sacramento|CA|kvie
KUVS|univision|Sacramento|CA|univision 19
KCSO|telemundo|Sacramento|CA|telemundo sacramento
KDNL|abc|St. Louis|MO|abc 30 st louis
KMOV|cbs|St. Louis|MO|kmov,news 4 st louis
KSDK|nbc|St. Louis|MO|ksdk
KTVI|fox|St. Louis|MO|fox 2 st louis
KPLR|cw|St. Louis|MO|
KETC|pbs|St. Louis|MO|nine pbs
KATU|abc|Portland|OR|katu
KOIN|cbs|Portland|OR|koin 6,koin
KGW|nbc|Portland|OR|kgw 8,kgw
KPTV|fox|Portland|OR|fox 12 oregon,fox 12 portland
KRCW|cw|Portland|OR|
KOPB|pbs|Portland|OR|opb
WSOC|abc|Charlotte|NC|wsoc 9,wsoc
WBTV|cbs|Charlotte|NC|wbtv
WCNC|nbc|Charlotte|NC|wcnc
WJZY|fox|Charlotte|NC|fox 46 charlotte
WTAE|abc|Pittsburgh|PA|wtae
KDKA|cbs|Pittsburgh|PA|kdka
WPXI|nbc|Pittsburgh|PA|wpxi
WPGH|fox|Pittsburgh|PA|fox 53 pittsburgh
WQED|pbs|Pittsburgh|PA|wqed
WTVD|abc|Durham|NC|abc11,abc 11 raleigh
WNCN|cbs|Raleigh|NC|cbs 17
WRAL|nbc|Raleigh|NC|wral
WRAZ|fox|Raleigh|NC|fox 50 raleigh
WLFL|cw|Raleigh|NC|cw22
WMAR|abc|Baltimore|MD|wmar
WJZ|cbs|Baltimore|MD|wjz,cbs baltimore
WBAL|nbc|Baltimore|MD|wbal
WBFF|fox|Baltimore|MD|fox 45 baltimore,fox45
WNUV|cw|Baltimore|MD|cw54
WRTV|abc|Indianapolis|IN|wrtv
WTTV|cbs|Indianapolis|IN|cbs4 indy,cbs 4 indianapolis
WTHR|nbc|Indianapolis|IN|wthr
WXIN|fox|Indianapolis|IN|fox 59 indianapolis,fox59
KGTV|abc|San Diego|CA|10news san diego,abc 10 san diego
KFMB|cbs|San Diego|CA|cbs 8 san diego,cbs8
KNSD|nbc|San Diego|CA|nbc 7 san diego,nbc san diego
KSWB|fox|San Diego|CA|fox 5 san diego
KPBS|pbs|San Diego|CA|kpbs
WKRN|abc|Nashville|TN|wkrn
WTVF|cbs|Nashville|TN|newschannel 5 nashville,wtvf
WSMV|nbc|Nashville|TN|wsmv
WZTV|fox|Nashville|TN|fox 17 nashville
WNPT|pbs|Nashville|TN|nashville pbs
WTNH|abc|New Haven|CT|wtnh
WFSB|cbs|Hartford|CT|wfsb
WVIT|nbc|Hartford|CT|nbc connecticut
WTIC|fox|Hartford|CT|fox 61
KTVX|abc|Salt Lake City|UT|abc4 utah,abc 4 utah
KUTV|cbs|Salt Lake City|UT|kutv
KSL|nbc|Salt Lake City|UT|ksl 5,ksl tv
KSTU|fox|Salt Lake City|UT|fox 13 utah,fox 13 salt lake
KUED|pbs|Salt Lake City|UT|pbs utah
KMBC|abc|Kansas City|MO|kmbc
KCTV|cbs|Kansas City|MO|kctv 5,kctv
KSHB|nbc|Kansas City|MO|kshb
WDAF|fox|Kansas City|MO|fox 4 kansas city,fox4 kc
KCPT|pbs|Kansas City|MO|kansas city pbs
KSAT|abc|San Antonio|TX|ksat
KENS|cbs|San Antonio|TX|kens 5,kens
WOAI|nbc|San Antonio|TX|woai,news 4 san antonio
KABB|fox|San Antonio|TX|fox san antonio
KWEX|univision|San Antonio|TX|univision 41 san antonio
KVDA|telemundo|San Antonio|TX|telemundo san antonio
WSYX|abc|Columbus|OH|abc 6 columbus
WBNS|cbs|Columbus|OH|10tv,wbns
WCMH|nbc|Columbus|OH|nbc4 columbus,nbc 4 columbus
WTTE|fox|Columbus|OH|fox 28 columbus
KVUE|abc|Austin|TX|kvue
KEYE|cbs|Austin|TX|cbs austin
KXAN|nbc|Austin|TX|kxan
KTBC|fox|Austin|TX|fox 7 austin
KLRU|pbs|Austin|TX|klru
KAKW|univision|Killeen|TX|
WCPO|abc|Cincinnati|OH|wcpo
WKRC|cbs|Cincinnati|OH|local 12 cincinnati,wkrc
WLWT|nbc|Cincinnati|OH|wlwt
WXIX|fox|Cincinnati|OH|fox 19 cincinnati,fox19
WISN|abc|Milwaukee|WI|wisn
WDJT|cbs|Milwaukee|WI|cbs 58
WTMJ|nbc|Milwaukee|WI|tmj4,tmj 4
WITI|fox|Milwaukee|WI|fox 6 milwaukee,fox6
KTNV|abc|Las Vegas|NV|13 action news las vegas,ktnv
KLAS|cbs|Las Vegas|NV|8 news now,klas
KSNV|nbc|Las Vegas|NV|news 3 las vegas,ksnv
KVVU|fox|Henderson|NV|fox 5 vegas,fox 5 las vegas
KLVX|pbs|Las Vegas|NV|vegas pbs
KINC|univision|Las Vegas|NV|
WLOS|abc|Asheville|NC|wlos
WSPA|cbs|Spartanburg|SC|wspa
WYFF|nbc|Greenville|SC|wyff
WHNS|fox|Greenville|SC|fox carolina
WJXX|abc|Jacksonville|FL|first coast news
WTEV|cbs|Jacksonville|FL|action news jax
WTLV|nbc|Jacksonville|FL|
WFOX|fox|Jacksonville|FL|fox 30 jacksonville
KOCO|abc|Oklahoma City|OK|koco
KWTV|cbs|Oklahoma City|OK|news 9 oklahoma,kwtv
KFOR|nbc|Oklahoma City|OK|kfor
KOKH|fox|Oklahoma City|OK|fox 25 oklahoma
WATN|abc|Memphis|TN|local 24 memphis
WREG|cbs|Memphis|TN|wreg
WMC|nbc|Memphis|TN|action news 5 memphis
WHBQ|fox|Memphis|TN|fox 13 memphis
WGNO|abc|New Orleans|LA|wgno
WWL|cbs|New Orleans|LA|wwl
WDSU|nbc|New Orleans|LA|wdsu
WVUE|fox|New Orleans|LA|fox 8 new orleans
WHAS|abc|Louisville|KY|whas 11,whas
WLKY|cbs|Louisville|KY|wlky
WAVE|nbc|Louisville|KY|wave 3 louisville
WDRB|fox|Louisville|KY|wdrb
WKBW|abc|Buffalo|NY|wkbw,7 news buffalo
WIVB|cbs|Buffalo|NY|wivb
WGRZ|nbc|Buffalo|NY|wgrz
WUTV|fox|Buffalo|NY|fox 29 buffalo
WRIC|abc|Richmond|VA|wric
WTVR|cbs|Richmond|VA|cbs 6 richmond,wtvr
WWBT|nbc|Richmond|VA|nbc12 richmond,nbc 12 richmond
WRLH|fox|Richmond|VA|fox richmond
WBMA|abc|Birmingham|AL|abc 33 40
WIAT|cbs|Birmingham|AL|cbs 42 birmingham
WVTM|nbc|Birmingham|AL|wvtm
WBRC|fox|Birmingham|AL|fox 6 birmingham
KOAT|abc|Albuquerque|NM|koat
KRQE|cbs|Albuquerque|NM|krqe
KOB|nbc|Albuquerque|NM|kob 4
KASA|fox|Albuquerque|NM|fox new mexico
KLUZ|univision|Albuquerque|NM|
WVEC|abc|Norfolk|VA|13newsnow,13 news now
WTKR|cbs|Norfolk|VA|wtkr
WAVY|nbc|Portsmouth|VA|wavy
WVBT|fox|Virginia Beach|VA|fox 43 norfolk
KITV|abc|Honolulu|HI|kitv
KGMB|cbs|Honolulu|HI|hawaii news now
KHNL|nbc|Honolulu|HI|
KHON|fox|Honolulu|HI|khon
KTUL|abc|Tulsa|OK|ktul
KOTV|cbs|Tulsa|OK|news on 6
KJRH|nbc|Tulsa|OK|kjrh
KOKI|fox|Tulsa|OK|fox 23 tulsa
KFSN|abc|Fresno|CA|abc30 fresno,abc 30 fresno
KGPE|cbs|Fresno|CA|cbs 47 fresno
KSEE|nbc|Fresno|CA|ksee
KMPH|fox|Fresno|CA|fox 26 fresno
KFTV|univision|Hanford|CA|
KNSO|telemundo|Merced|CA|
KETV|abc|Omaha|NE|ketv
KMTV|cbs|Omaha|NE|kmtv
WOWT|nbc|Omaha|NE|wowt
KPTM|fox|Omaha|NE|fox 42 omaha
WHAM|abc|Rochester|NY|13wham
WROC|cbs|Rochester|NY|wroc
WHEC|nbc|Rochester|NY|whec
WUHF|fox|Rochester|NY|fox rochester
WSYR|abc|Syracuse|NY|wsyr
WTVH|cbs|Syracuse|NY|cbs 5 syracuse
WSTM|nbc|Syracuse|NY|cny central
WSYT|fox|Syracuse|NY|fox 68 syracuse
WTEN|abc|Albany|NY|wten
WRGB|cbs|Schenectady|NY|cbs 6 albany,wrgb
WNYT|nbc|Albany|NY|wnyt
WXXA|fox|Albany|NY|fox 23 albany
WLNE|abc|Providence|RI|abc6 providence
WPRI|cbs|Providence|RI|wpri
WJAR|nbc|Providence|RI|wjar
WNAC|fox|Providence|RI|fox providence
WZZM|abc|Grand Rapids|MI|wzzm
WWMT|cbs|Kalamazoo|MI|wwmt
WOOD|nbc|Grand Rapids|MI|wood tv8,woodtv
WXMI|fox|Grand Rapids|MI|fox 17 west michigan
KXLY|abc|Spokane|WA|kxly
KREM|cbs|Spokane|WA|krem
KHQ|nbc|Spokane|WA|khq
KAYU|fox|Spokane|WA|fox 28 spokane
KIVI|abc|Boise|ID|idaho news 6
KBOI|cbs|Boise|ID|kboi
KTVB|nbc|Boise|ID|ktvb
KNIN|fox|Boise|ID|fox 9 boise
KOLO|abc|Reno|NV|kolo
KTVN|cbs|Reno|NV|ktvn
KRNV|nbc|Reno|NV|krnv
KRXI|fox|Reno|NV|fox 11 reno
KGUN|abc|Tucson|AZ|kgun
KOLD|cbs|Tucson|AZ|kold
KVOA|nbc|Tucson|AZ|kvoa
KMSB|fox|Tucson|AZ|fox 11 tucson
KHRR|telemundo|Tucson|AZ|
KVIA|abc|El Paso|TX|kvia
KDBC|cbs|El Paso|TX|cbs 4 el paso
KTSM|nbc|El Paso|TX|ktsm
KFOX|fox|El Paso|TX|kfox
KINT|univision|El Paso|TX|
KTDO|telemundo|Las Cruces|NM|
KATV|abc|Little Rock|AR|katv
KTHV|cbs|Little Rock|AR|thv11
KARK|nbc|Little Rock|AR|kark
KLRT|fox|Little Rock|AR|fox 16 little rock
WOI|abc|Des Moines|IA|local 5 des moines
KCCI|cbs|Des Moines|IA|kcci
WHO|nbc|Des Moines|IA|who 13
KDSM|fox|Des Moines|IA|fox 17 des moines
KAKE|abc|Wichita|KS|kake
KWCH|cbs|Wichita|KS|kwch
KSN|nbc|Wichita|KS|ksn
KSAS|fox|Wichita|KS|fox kansas
WATE|abc|Knoxville|TN|wate
WVLT|cbs|Knoxville|TN|wvlt
WBIR|nbc|Knoxville|TN|wbir
WTNZ|fox|Knoxville|TN|fox 43 knoxville
WTVG|abc|Toledo|OH|13abc
WTOL|cbs|Toledo|OH|wtol
WNWO|nbc|Toledo|OH|wnwo
WUPW|fox|Toledo|OH|fox toledo
WKEF|abc|Dayton|OH|abc 22 dayton
WHIO|cbs|Dayton|OH|whio
WDTN|nbc|Dayton|OH|wdtn
WRGT|fox|Dayton|OH|fox 45 dayton
WCIV|abc|Charleston|SC|wciv
WCSC|cbs|Charleston|SC|live 5 news
WCBD|nbc|Charleston|SC|wcbd
WTAT|fox|Charleston|SC|fox 24 charleston
WKOW|abc|Madison|WI|wkow
WISC|cbs|Madison|WI|wisc
''';
