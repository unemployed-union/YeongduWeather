# YeongduWeather 제품 명세

기준일 2026-11-26 (KST)

## 제품과 범위

대한민국의 현재 날씨와 예보를 기상청 자료로 보여주는 한국어 iPhone·iPad 앱이다. 사용자는 현재 위치 또는 저장 지역을 선택하고, 한 화면에서 지금의 날씨와 시간별·일별 전망을 본다. 홈 화면 위젯은 같은 지역의 핵심 값을 보여준다. Apple 날씨 앱의 정보 우선순위와 탐색 흐름을 참고한다. YeongduWeather의 색상, 카드 배치, 도형과 모션은 독자적으로 설계한다. [Apple 날씨 사용자 가이드](https://support.apple.com/guide/iphone/check-the-weather-iph1ac0b35f/ios), [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/#copycats)

- **이번 단계** — 설계 문서, SwiftUI 앱 시작 화면, 소형·중형 WidgetKit 자리표시자, 공유 Xcode 스킴.
- **첫 기능 단계** — 기상청 단기예보 조회 계약 확인, 무인증 픽스처 테스트, 격자 변환, 현재 위치와 수동 선택, 실황·시간별 기본 예보 화면까지 연결. 개인 인증키를 사용하는 직접 연결 경로는 위의 현재 설정을 따른다.
- **후속 단계** — 지역 편집, 예보 상세 화면과 조건별 모션, App Groups 및 지역 선택형 위젯, 중기예보·특보 어댑터. 레이더, 대기질, 자외선, 일출·일몰과 앱 알림은 해당 데이터 및 권한을 검증한 뒤 추가한다.

SwiftUI와 시스템 프레임워크만으로 시작한다. Xcode **27.2**, iOS SDK **27.2**, Swift 컴파일러 **6.4**의 Swift 6 언어 모드를 사용한다. 최소 배포 버전은 구성형 위젯과 기본 SwiftUI 화면의 공통 기반인 **iOS 17.0**으로 선택했다. 최신 시각 효과는 공개 API의 가용성을 확인하고 적용하며, 낮은 버전에는 시스템 기본 재질과 정적 배경을 제공한다. [Xcode 지원 표](https://developer.apple.com/xcode/system-requirements/), [Xcode 27.2 릴리스 노트](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_2-release-notes), [구성형 위젯](https://developer.apple.com/documentation/widgetkit/making-a-configurable-widget)

## 개인 인증키로 실제 데이터 사용

최초 실행에서 공공데이터포털 일반 인증키를 입력하고 단기예보 연결을 검증한다. 중기예보와 기상특보는 개별 활용신청이 필요한 선택 서비스다. 앱은 HTTPS로 직접 요청하고 기기의 Keychain에 키를 보관한다. 위젯은 앱이 작성한 공용 스냅샷을 읽는다. 세 서비스의 포털 페이지는 개발계정 신청 가능 트래픽을 각각 10,000으로 안내하며 승인 한도는 계정에서 확인한다. [단기예보](https://www.data.go.kr/data/15084084/openapi.do), [중기예보](https://www.data.go.kr/data/15059468/openapi.do), [기상특보](https://www.data.go.kr/data/15000415/openapi.do?lang=ko)

## 기상청 데이터 제품

발표와 API 조회 가능 시각을 KST로 다룬다. 선택한 기본 경로는 공공데이터포털의 기상청 REST API다. API허브의 격자 파일, 지점 조회 API, 날씨누리 표출은 각자 갱신·배포 계약을 가진다.

| 데이터 제품 | 제공 데이터 | 발표·해상도·제약 |
| --- | --- | --- |
| 초단기실황 `getUltraSrtNcst` | 대표 AWS 기온·습도·바람·강수량·강수형태 | 공공데이터포털은 매시 정시 `base_time`. API허브 격자 실황은 10분 간격. 값은 사용자 위치의 직접 관측 대신 격자에 대응하는 대표 관측이다. [단기예보 조회서비스](https://www.data.go.kr/data/15084084/openapi.do), [API허브 예특보](https://apihub.kma.go.kr/apiList.do?seqApi=10) |
| 초단기예보 `getUltraSrtFcst` | 기온·하늘상태·강수형태·1시간 강수량·낙뢰·습도·바람 | 지점 조회의 기본 회차는 매시 30분으로 두고 포털 배포 시각을 실측한다. 유효시각은 1시간 단위, 약 6시간 범위. 10분 간격으로 생산하는 API허브 격자 제품에는 2026-06-23 12 KST 이후 강수확률(`POP`)이 문서화돼 있다. 날씨누리는 11월 2일부터 초단기 1시간 신적설을 제공한다. 선택한 지점 API에서 두 항목을 사용하려면 실제 필드를 확인한다. [단기예보 조회서비스](https://www.data.go.kr/data/15084084/openapi.do), [API허브 예특보](https://apihub.kma.go.kr/apiList.do?seqApi=10), [기상청 2026-11-26 보도자료](https://www.kma.go.kr/kma/servlet/NeoboardProcess?bid=press&fno=3&k=ATC202611260821023_89e8f89e-d2da-48ab-a91d-329598126fae.pdf&mode=download&num=1194778&ses=USERSESSION) |
| 단기예보 `getVilageFcst` 및 버전 `getFcstVersion` | 시간대별 기온·하늘상태·강수형태·확률·양·신적설·습도·바람, 일 최고·최저 기온, 예보판 식별 보조 | 02·05·08·11·14·17·20·23시 발표. 5 km 격자. 기본 구간은 1시간 간격이다. 확대 공지와 자료 설명에 따르면 02~14시 회차의 글피, 17~23시 회차의 그글피는 3시간 간격이며 강수량·신적설·풍속에 정성 코드가 들어간다. 종단 날짜와 간격은 수신 시각 목록으로 판정한다. [단기예보 조회서비스](https://www.data.go.kr/data/15084084/openapi.do), [API 변경 공지](https://apihub.kma.go.kr/notice.do?seqNotice=33), [자료 설명](https://data.kma.go.kr/data/rmt/rmtList.do?code=420&pgmNo=572) |
| 기존 중기예보 `getMidLandFcst`, `getMidTa`, `getMidFcst` | 광역 육상 하늘상태·강수확률, 도시별 최고·최저, 별도 전망문 | 11월 26일까지 06·18시, 11월 27일부터 18시 한 회차를 조회한다. 최근 24시간 조회, 광역·도시별 `regId`, 오전·오후 또는 일별 필드를 사용한다. 설명의 예보 종료일과 개별 필드가 다를 수 있어 날짜 범위와 가용성은 실제 응답 검증 후 확정한다. [중기예보 조회서비스](https://www.data.go.kr/data/15059468/openapi.do) |
| 상세 디지털 중기예보 | 5 km 육상 격자 예보와 강수 가능성 단계·변화 경향 | 기상청은 2026-11-26 시행을 발표했다. 매일 18시, 발표일 기준 5~7일 후 3~6시간·8~10일 후 6시간 간격이다. 날씨누리·날씨알리미 제공이 확인됐으며 앱에서 연동할 공개 엔드포인트, 스키마와 권한은 확인이 필요하다. [기상청 시행 발표](https://www.kma.go.kr/kma/servlet/NeoboardProcess?bid=press&fno=3&k=ATC202611260821023_89e8f89e-d2da-48ab-a91d-329598126fae.pdf&mode=download&num=1194778&ses=USERSESSION) |
| 기상특보 조회서비스 | 주의보·경보, 특보 통보문·발효 현황·예비특보 | 수시 발표를 조회한다. 격자와 별도의 특보 구역 코드와 발표·발효·해제 시각이 필요하다. 특보 카드에는 원문과 출처를 연결한다. [기상특보 조회서비스](https://www.data.go.kr/data/15000415/openapi.do) |
| 기상청 레이더 초단기 강수예측 | 강수량 공역의 관측·예측 프레임 | MOTION 자료는 10분 간격으로 최대 6시간 예측한다. API허브 PNG와 별도 신청 BIN 경로가 문서화돼 있다. 지도 구현은 프레임 투영·범례·권리·트래픽 확인이 필요하다. [기상청 기상기후데이터 안내서, 레이더](https://www.kma.go.kr/weatherclimate_data/2026_data_wc.pdf) |

단기예보 포털은 개발계정 신청 가능 트래픽을 **10,000**으로 표기하며, 운영계정 증량은 활용사례 등록 후 신청할 수 있다. 실제 승인 한도·집계 시간·초당 제한·서비스별 이용조건은 운영 전에 포털 계정에서 확인한다. API허브의 인증키와 일별 호출·용량 한도는 독립적이다. 앱 상세에 기상청 출처, 자료 시각, 원문 또는 제공처 링크를 표시한다. [단기예보 포털의 이용 조건·오류 안내](https://www.data.go.kr/data/15084084/openapi.do), [API허브 이용안내](https://apihub.kma.go.kr/apiInfo.do)

## 데이터와 플랫폼의 기능 범위

### 채택한 데이터 계약에서 빠진 값

| 기능 | 제공 범위와 제품 결정 |
| --- | --- |
| Apple식 다음 1시간 분 단위 강수 그래프와 시작·종료 알림 | 동네예보 API는 1시간 단위 예보다. 기상청 레이더는 10분 단위 별도 제품이므로 지도 후보로 둔다. 시간별 수치를 분 단위로 보간해 제공하지 않는다. Apple 지원 문서의 다음 1시간 강수 지원 국가에도 한국이 포함되어 있지 않다. [기상청 레이더 안내서](https://www.kma.go.kr/weatherclimate_data/2026_data_wc.pdf), [Apple 날씨 데이터 출처](https://support.apple.com/ko-kr/105038) |
| 체감온도·시정·기압·이슬점·돌풍 | 기본 격자 실황·예보 계약에 공통으로 포함되지 않는다. 기상청 ASOS 및 API허브의 별도 관측·객관분석 제품에 일부 요소가 있다. 결합하려면 관측 지점·거리·품질·시간 기준을 정의한다. 계산한 경우 추정값으로 표시한다. [기상청 API허브 지상관측](https://apihub.kma.go.kr/apiList.do), [AWS 객관분석](https://apihub.kma.go.kr/apiList.do?seqApi=971) |
| 자외선·대기질 | 자외선은 기상청 별도 관측 제품 또는 기상청 자료 기반 생활안전지도 지수의 가용성을 확인한다. 대기질은 한국환경공단 에어코리아의 측정소와 통합대기환경지수로 추가할 수 있다. [기상청 자외선 관측](https://apihub.kma.go.kr/apiList.do?seqApi=2&seqApiSub=245), [생활안전지도 자외선지수](https://www.data.go.kr/data/15149442/openapi.do), [에어코리아](https://www.data.go.kr/data/15073855/openapi.do) |
| 일출·일몰·달 정보 | 일출·일몰 또는 월출·월몰은 한국천문연구원 출몰시각 자료를 후보로 둔다. 달 위상은 별도 천문 데이터 또는 검증된 계산이 필요하다. 해당 데이터가 연결될 때까지 정밀 시각을 표시하지 않는다. [한국천문연구원 출몰시각](https://www.data.go.kr/data/15012688/openapi.do) |
| 전 세계 예보·정밀한 10일 예보 | 첫 릴리스의 범위는 대한민국. 유효한 날짜만 표시하고, 광역 중기 자료가 붙으면 지역 해상도를 표시한다. 10일 목록은 국내 상세 중기 연동을 검증한 후 제공한다. [공공데이터포털 중기예보](https://www.data.go.kr/data/15059468/openapi.do), [Apple 날씨 데이터 출처](https://support.apple.com/ko-kr/105038) |

### iOS 공개 API로 구현 가능한 동작과 시스템 제약

| 요구 | 공개 API로 설계하는 동작 | 공개 계약의 경계 |
| --- | --- | --- |
| 날씨 화면·모션·지도 | SwiftUI로 정보 계층과 전환, MapKit으로 출처를 표시한 독자 레이더 레이어 | Apple 날씨 앱의 내부 뷰, 애니메이션 에셋·렌더러, 자체 날씨 지도 타일과 도시 목록을 불러오는 공개 계약은 확인되지 않았다. WeatherKit은 별도 데이터 서비스다. [WeatherKit](https://developer.apple.com/documentation/weatherkit), [MapKit](https://developer.apple.com/documentation/mapkit) |
| 홈 화면 위젯 | WidgetKit 타임라인과 App Intents 지역 설정, 데이터 변경 시 제한된 전환 | 시스템이 위젯 렌더링·갱신 시점을 조정한다. 정시 리로드, 상시 네트워킹·위치 추적, 앱과 동일한 연속 입자 모션을 전제로 설계할 수 없다. [WidgetKit 갱신](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date), [위젯 전환](https://developer.apple.com/documentation/widgetkit/animating-data-updates-in-widgets-and-live-activities), [위젯 위치](https://developer.apple.com/documentation/widgetkit/accessing-location-information-in-widgets) |
| 특보와 알림 | 앱 내 기상청 특보, 추후 사용자 동의를 받은 일반 APNs 알림 | 정부 재난문자나 Apple 날씨 앱의 내장 알림 경로를 재사용할 공개 API는 확인되지 않았다. 백그라운드 실행과 푸시 전달은 정확한 시각을 보장하지 않는다. [UserNotifications](https://developer.apple.com/documentation/usernotifications), [BackgroundTasks 예약](https://developer.apple.com/documentation/backgroundtasks/bgtaskrequest/earliestbegindate) |

## 화면과 컴포넌트

| 참고하는 흐름 | YeongduWeather 컴포넌트 |
| --- | --- |
| 위치와 현재 기온 파악 | `WeatherDashboard`의 현재 날씨 요약에 지역, 관측 기온, 날씨 상태, 오늘 최고·최저를 표시한다. 실황에 없는 하늘 상태를 최신 유효 예보로 표현할 때 예보임을 표시한다. |
| 시간·일별 전망 훑기 | `HourlyForecastStrip`은 가로 스크롤, `DailyForecastList`는 세로 목록과 같은 단위의 최고·최저 범위 막대를 사용한다. 카드 헤더에서 각각의 상세 화면을 연다. |
| 습도·바람 등 상세 확인 | `WeatherMetricsGrid`는 단위와 시각을 표시하는 적응형 카드로 구성한다. 큰 글자에서는 한 열로 접고 유효한 항목만 노출한다. |
| 위험 정보·강수 지도 | 검증된 특보가 있을 때 상단 `WeatherAlertBanner`를 표시한다. 후속 `PrecipitationMap`은 관측·예측 범례와 재생/정지, 유효시각을 제공한다. |
| 지역 변경 및 저장 | `LocationsScreen`의 검색·저장 목록에서 지역을 선택한다. 위치 권한이 거부되거나 범위 밖이면 수동으로 지역을 고를 수 있다. |
| 홈 화면에서 짧게 확인 | 소형은 지역·기온·상태, 중형은 짧은 시간별 예보를 추가한다. App Intents로 저장 지역 또는 마지막 확인 위치를 선택하고 탭하면 해당 지역을 연다. |

시스템 라이트·다크에 맞는 배경과 텍스트를 사용하고 밝은 장면 위에도 대비를 확보한다. 시간과 날씨 상태는 텍스트·기호로 함께 표시한다. Dynamic Type, VoiceOver 읽기 순서·단위, 동작 줄이기, 대비 증가, 위젯의 틴트 및 투명 배경을 확인한다. [Apple 접근성 HIG](https://developer.apple.com/design/human-interface-guidelines/accessibility), [위젯 HIG](https://developer.apple.com/design/human-interface-guidelines/widgets)

## 날씨 상태별 장면

| 상태 | 앱의 효과 |
| --- | --- |
| 맑음·낮 / 맑음·밤 | 서로 다른 그라디언트와 해·달을 사용한다. 검증된 일출·일몰이 없으면 KST 시각에 따른 배경 테마를 적용한다. |
| 구름 많음·흐림 | 직접 그린 반투명 구름을 저속으로 이동시킨다. 흐림은 구름층의 농도로 구별한다. |
| 비·소나기 / 눈·비눈 | SwiftUI `Canvas`에 제한된 입자를 그린다. 강수량이 결측이면 약한 기본 효과를 쓴다. |
| 뇌우·안개·미확인 | 신뢰 가능한 조건 코드가 있으면 천둥은 저대비 구름 변화, 안개는 정적 안개층을 사용한다. 미확인은 중립 그라디언트로 표시한다. |

`TimelineView(.animation)`으로 화면이 보이는 동안에만 장면을 그린다. 동작 줄이기, 저전력 모드, 화면 비활성화에서는 정적 장면을 사용한다. 위젯은 정적 색상과 SF Symbols를 기본으로 하고, 지원되는 데이터 전환만 사용한다. [SwiftUI TimelineView](https://developer.apple.com/documentation/swiftui/timelineview), [위젯 전환](https://developer.apple.com/documentation/widgetkit/animating-data-updates-in-widgets-and-live-activities)

## 기능 검증 기준

- 최초 실행은 위치 요청 없이 열리고 사용자가 현재 위치를 선택할 때 권한을 묻는다. 거부·대략적 위치·국외·오프라인 상태에서 수동 지역을 선택할 수 있다.
- 실황, 예보, 저장된 자료에 각각 관측·유효·갱신 시각이 표시된다. 누락 데이터를 0, 맑음 또는 특보 없음으로 표시하지 않는다.
- 위젯의 지역 선택, 오래된 자료 표기, 지역 딥 링크를 실제 홈 화면에서 확인한다. 타임라인 동작은 여러 날에 걸쳐 기기에서 확인한다.
- 화면 읽기 순서와 큰 글자 레이아웃을 접근성 설정으로 검증하고, 스크롤 중 애니메이션 성능을 실기기에서 측정한다. 개발 단계별 테스트 범위는 [아키텍처 문서](ARCHITECTURE.md#테스트-전략)에 따른다.
