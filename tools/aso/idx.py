# Which store localizations Apple indexes in which storefront (aso.dev cross-localization table, Dec 2026) + market weights.
EN_GB_ONLY = "AF AL AO AI AG AM AZ BS BB BY BM BT BW VG BN BG CV KY DM EE SZ FJ GM GE GH GD IS IE JM KZ KE XK KG LV LR LT MW MV MT FM MD MN MS MZ MM NA NR NP NG MK PK PW PG PH ST SL SB ZA LK KN LC VC TJ TZ TO TM TC UG UZ ZM ZW GB".split()
IDX = {c: ["en-GB"] for c in EN_GB_ONLY}
ES_MX = "AR BO CL CO CR DO EC SV GT HN MX NI PA PY PE VE".split()
for c in ES_MX: IDX[c] = ["es-MX", "en-GB"]
IDX.update({
 "US": ["en-US","ar-SA","zh-Hans","zh-Hant","fr-FR","ko","pt-BR","ru","es-MX","vi"],
 "AU": ["en-AU","en-GB"], "NZ": ["en-GB","en-AU"], "CA": ["en-CA","fr-CA"],
 "DE": ["de-DE","en-GB"], "AT": ["de-DE","en-GB"], "CH": ["de-DE","en-GB","fr-FR","it"], "LU": ["en-GB","fr-FR","de-DE"], "LI": ["de-DE","en-GB"],
 "FR": ["fr-FR","en-GB"], "BE": ["en-GB","nl-NL","fr-FR"], "NL": ["nl-NL","en-GB"], "SR": ["en-GB","nl-NL"],
 "IT": ["it","en-GB"], "ES": ["es-ES","ca","en-GB"], "PT": ["pt-PT","en-GB"], "BR": ["pt-BR","en-GB"],
 "JP": ["ja","en-US"], "KR": ["ko","en-GB"], "CN": ["zh-Hans","en-GB"], "TW": ["zh-Hant","en-GB"], "HK": ["zh-Hant","en-GB"], "MO": ["zh-Hant","en-GB"],
 "SG": ["en-GB","zh-Hans"], "MY": ["en-GB","ms"], "ID": ["en-GB","id"], "TH": ["en-GB","th"], "VN": ["en-GB","vi"],
 "RU": ["ru","en-GB","uk"], "UA": ["en-GB","uk","ru"], "TR": ["en-GB","tr"], "CY": ["en-GB","el","tr"], "GR": ["el","en-GB"],
 "PL": ["en-GB","pl"], "CZ": ["en-GB","cs"], "SK": ["en-GB","sk"], "HU": ["en-GB","hu"], "RO": ["en-GB","ro"], "SI": ["en-GB","sl"],
 "HR": ["en-GB","hr"], "BA": ["en-GB","hr"], "ME": ["en-GB","hr"], "RS": ["en-GB","hr"],
 "DK": ["en-GB","da"], "NO": ["en-GB","no"], "SE": ["sv","en-GB"], "FI": ["en-GB","fi"], "IL": ["en-GB","he"], "IN": ["en-GB","hi"],
 "BH": ["en-GB","ar-SA"], "IQ": ["en-GB","ar-SA"], "JO": ["en-GB","ar-SA"], "KW": ["en-GB","ar-SA"], "LY": ["en-GB","ar-SA"], "OM": ["en-GB","ar-SA"],
 "QA": ["en-GB","ar-SA"], "SA": ["en-GB","ar-SA"], "AE": ["en-GB","ar-SA"], "YE": ["en-GB","ar-SA"], "EG": ["en-GB","ar-SA","fr-FR"],
 "LB": ["en-GB","ar-SA","fr-FR"], "MA": ["en-GB","ar-SA","fr-FR"], "MR": ["en-GB","ar-SA","fr-FR"], "TN": ["en-GB","ar-SA","fr-FR"], "DZ": ["en-GB","ar-SA","fr-FR"],
 "BZ": ["en-GB","es-MX"], "UY": ["en-GB","es-MX"], "CM": ["fr-FR","en-GB"], "CI": ["fr-FR","en-GB"], "SC": ["en-GB","fr-FR"], "TT": ["en-GB","fr-FR"], "VU": ["en-GB","fr-FR"], "MU": ["en-GB","fr-FR"],
})
for c in "BJ BF KH TD CD CG GA GW GY LA MG ML NE RW SN".split(): IDX.setdefault(c, ["en-GB","fr-FR"])
# 2025 mobile-game revenue, $B (allcorrectgames Mobile Game Market Index 2025); others: small default
REV = {"CN":37.6,"US":24.2,"JP":12,"KR":4.94,"DE":2.43,"GB":2.42,"ID":1.61,"IN":1.42,"BR":1.41,"TW":1.37,"CA":1.36,"FR":1.35,"MX":1.25,"AU":1.1,
 "IT":0.996,"TR":0.899,"SA":0.866,"TH":0.853,"PH":0.72,"MY":0.682,"ES":0.57,"VN":0.565,"PL":0.554,"NL":0.524,"CH":0.431,"HK":0.394,"SG":0.38,"AE":0.351,"IL":0.347}
IOS_USERS_M = {"CN":169,"US":101,"JP":36.6,"KR":8.01,"DE":13.3,"GB":16.1,"ID":14.6,"IN":27,"BR":16,"TW":7.56,"CA":10.8,"FR":7.9,"MX":15.5,"AU":6.57,
 "IT":8.72,"TR":11.2,"SA":7.46,"TH":12.2,"PH":9.93,"MY":7.31,"ES":7.16,"VN":21.5,"PL":3.98,"NL":3.41,"CH":2.23,"HK":2.13,"SG":1.43,"AE":1.51,"IL":1.36}
def weight(c): return REV.get(c, 0.12)
