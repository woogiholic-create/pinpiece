import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// 앱에 넣은 자료와 글꼴의 출처·라이선스. Flutter 패키지 라이선스와 함께 '오픈소스 라이선스' 화면에 보인다.
/// GeoNames(CC BY 4.0)는 출처를 앱 안에 밝혀야 한다.
class DataSource {
  const DataSource(this.packages, this.text);
  final List<String> packages;
  final String text;
}

const dataSources = <DataSource>[
  DataSource(['GeoNames'], '''
도시·나라 이름 자료: GeoNames (https://www.geonames.org/)
Licensed under the Creative Commons Attribution 4.0 License (CC BY 4.0).
https://creativecommons.org/licenses/by/4.0/
PinPiece 는 GeoNames 의 cities1000, alternateNames, countryInfo 자료를 앱용 도시 목록으로 줄이고 한국어 표기를 다듬어 씁니다.
City and country names: GeoNames, CC BY 4.0. Data was reduced and some Korean names were adjusted for this app.'''),
  DataSource(['Natural Earth'], '''
세계 지도 경계선·주요 도시: Natural Earth (https://www.naturalearthdata.com/)
Made with Natural Earth. Free vector and raster map data @ naturalearthdata.com. Public domain.'''),
  DataSource(['OurAirports'], '''
공항 위치: OurAirports (https://ourairports.com/data/)
Public domain.'''),
  DataSource(['OpenStreetMap', 'OpenMapTiles', 'OpenFreeMap'], '''
지도 조각: OpenFreeMap (https://openfreemap.org/), © OpenMapTiles (https://openmaptiles.org/)
지도 자료 © OpenStreetMap contributors (https://www.openstreetmap.org/copyright),
available under the Open Database License (ODbL).'''),
  DataSource(['Pretendard'], '''
Pretendard (https://github.com/orioncactus/pretendard)
Copyright (c) 2021, Kil Hyung-jin. Licensed under the SIL Open Font License, Version 1.1.
https://openfontlicense.org/'''),
  DataSource(['DM Serif Display'], '''
DM Serif Display (https://github.com/googlefonts/dm-fonts)
Copyright 2014 The DM Serif Display Project Authors. Licensed under the SIL Open Font License, Version 1.1.
https://openfontlicense.org/'''),
];

bool _registered = false;

/// 앱을 켤 때 한 번. 라이선스 화면이 이 목록을 패키지 라이선스와 함께 보여 준다.
void registerDataLicenses() {
  if (_registered) return;
  _registered = true;
  LicenseRegistry.addLicense(() async* {
    for (final d in dataSources) {
      yield LicenseEntryWithLineBreaks(d.packages, d.text.trim());
    }
  });
}

/// 설정의 '오픈소스 라이선스·자료 출처'.
void openLicenses(BuildContext context, {required String legalese}) {
  registerDataLicenses();
  showLicensePage(
    context: context,
    applicationName: 'PinPiece',
    applicationVersion: const String.fromEnvironment('APP_VERSION', defaultValue: '1.0.0'),
    applicationLegalese: legalese,
  );
}
