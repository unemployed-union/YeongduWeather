# YeongduWeather 인수인계

## 현재 단계

2026-11-26 (KST) · 1단계 설계 및 Xcode 골격 완료. Xcode 27.2 / iOS SDK 27.2, Swift 6 언어 모드, iOS 17.0 이상. SwiftUI 앱과 소형·중형 WidgetKit 자리표시자를 한 프로젝트에서 빌드한다. 기상청 키와 Apple 개발팀 설정 없이 시뮬레이터 빌드가 가능하다.

## 주요 결정과 코드 위치

| 위치 | 내용 |
| --- | --- |
| [AGENTS.md](AGENTS.md) | 제공된 협업 규칙 원문. 각 단계의 독립 커밋과 인수인계를 유지한다. |
| [PROJECT_SPEC.md](PROJECT_SPEC.md) | 제품 범위, 공식 API 조사, Apple 날씨에서 참고한 흐름, 데이터와 공개 API의 제약. |
| [ARCHITECTURE.md](ARCHITECTURE.md) | 디렉터리, DFS 투영, KST 회차 선택·정규화, 서버 인증, App Groups 및 테스트 설계. |
| [YeongduWeather.xcodeproj](YeongduWeather.xcodeproj) | 앱 타깃이 위젯 확장을 빌드하고 `PlugIns/`에 포함하는 공유 스킴. 앱 ID는 `xyz.yeongdu.yeongduweather`, 확장 ID는 앱 ID의 `.widget` 접미사를 쓴다. |
| [YeongduWeatherApp.swift](YeongduWeather/App/YeongduWeatherApp.swift) | SwiftUI 앱 진입점과 데이터 연결 준비 화면. |
| [YeongduWeatherWidget.swift](YeongduWeatherWidget/YeongduWeatherWidget.swift), [Info.plist](YeongduWeatherWidget/Info.plist) | 정적 위젯 진입점, 갱신 없는 단일 자리표시 타임라인, 확장 등록. |
| [.gitignore](.gitignore) | Xcode 사용자 설정과 빌드 산출물 제외. |

앱은 기기에서 위·경도를 기상청 격자로 변환하고 게이트웨이는 서비스 키, 조회 회차, 정규화와 할당량을 관리하는 방향이다. 앱이 App Group 파일을 쓰고 위젯은 공유 내용을 읽는 구조를 채택했다. Apple 날씨는 정보 구성과 탐색 흐름의 참고이며 그래픽과 모션은 별도 디자인한다.

## 빌드와 검증

```sh
xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/yeongduweather-design-dd CODE_SIGNING_ALLOWED=NO build
xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' -derivedDataPath /tmp/yeongduweather-design-device-dd CODE_SIGNING_ALLOWED=NO build
xcrun simctl install booted /tmp/yeongduweather-design-dd/Build/Products/Debug-iphonesimulator/YeongduWeather.app
xcrun simctl launch booted xyz.yeongdu.yeongduweather
```

시뮬레이터가 여러 대 부팅돼 있으면 위 명령의 `booted`를 대상 UDID로 지정한다. 검증에는 iPhone 18 Pro, iOS 27.0을 사용했다.

- **빌드** — Debug 시뮬레이터 및 서명 없는 Release 기기용 빌드 성공. 최종 산출물에 위젯 확장과 WidgetKit 확장 식별자가 포함된 것을 확인했다. 프로젝트·plist·스킴 구문 검사 통과.
- **실행 확인** — iPhone 18 Pro 시뮬레이터에서 앱 설치·실행, 준비 화면의 라이트·다크 렌더링 확인. 홈 화면에 위젯을 추가하는 동작, iPad 화면과 실기기 설치·서명은 미검증.
- **자동 테스트** — 이번 단계에는 테스트 타깃이 없다. 위치·실데이터·App Groups·App Intents·위젯 갱신은 기능 단계에서 구현하고 검증한다.

## 미해결과 다음 단계

1. [아키텍처의 위치·격자와 정규화 절](ARCHITECTURE.md#위치와-격자)부터 시작한다. 공식 격자표와 회차 경계 및 결측 픽스처를 만들고 Swift Testing으로 검사한다. 자료의 발표와 공공데이터포털 조회 가능 시각은 개발 키를 서버에 주입해 확인한다.
2. 최소 게이트웨이 계약과 저장소를 만들고 Core Location 사용 중 권한·수동 지역 선택을 붙인다. 정상·거부·오프라인 상태에서 실황과 시간별 예보를 확인한다.
3. 상세 디지털 중기예보 공개 엔드포인트와 신적설·초단기 강수확률 필드의 실제 가용성은 확인이 필요하다. App Groups 등록·프로비저닝, App Intents 지역 설정과 실제 위젯은 후속 단계에서 다룬다.
