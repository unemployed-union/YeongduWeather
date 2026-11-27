# YeongduWeather 인수인계

## 6단계 디자인 개선

2026-11-27 (KST). 저장소의 Xcode 27.2, Swift 6, iOS 17.0 최소 배포 버전을 사용한다. 앱과 위젯은 기존 기상청 게이트웨이, 스냅샷, App Group, 지역·단위 설정과 App Intents 구조를 공유한다. Codex와 Antigravity는 루트의 [AGENTS.md](AGENTS.md)를 작업 규칙으로 읽는다. [Google Antigravity 규칙](https://antigravity.google/docs/rules/)

### 6.1 공통 디자인과 메인 화면

- iPhone 18 Pro의 변경 전 Mock 화면에서는 작은 지역명, 82pt 기온, 일정한 카드 헤더와 테두리, 파란색 그라디언트 위의 큰 단일 광원이 확인됐다. 첨부 참조에서는 현재 기온과 지역명이 더 크고, 요약과 예보 사이 여백이 넓으며, 예보 칸 사이 간격이 좁다.
- `DesignSystem/WeatherTheme.swift`와 `WeatherCardAndBackdrop.swift`에서 카드 반경과 간격, 재질 위 색과 대비를 조정했다. `WeatherHeroHeaderView`는 얇은 96pt 기본 기온과 큰 지역명, `HourlyForecastStripView`는 촘촘한 지연 로딩 열을 사용한다. `SavedLocationCardRow`는 SwiftUI 목록 안에서 지역명과 기온의 크기 차이를 키운다.
- iPhone 18 Pro (iOS 27.0)용 Debug 앱·위젯 통합 빌드 성공. 다음 작업은 상세 카드와 스크롤 전환이다.

### 6.2 상세 카드와 스크롤

- `WeatherDashboardView.swift`는 요약 헤더가 화면 위쪽을 벗어날 때만 축약 헤더 표시 상태를 바꾼다. 세로·가로 스크롤, 당겨서 새로고침과 지역 선택은 SwiftUI 기본 동작을 사용한다. 하단 위치·목록 버튼과 페이지 표시기에 공개 Liquid Glass 및 iOS 17 소재 대체를 적용했다.
- `DailyForecastCardView.swift`에서 일별 온도와 구분선을 정렬하고 범위·현재 점이 막대 안에 들어오도록 했다. `WeatherMetricsGridView.swift`는 바람·습도와 강수 지표를 묶고 기존 풍향을 작은 방위판으로 표시한다.
- iPhone 18 Pro용 Debug 앱·위젯 통합 빌드 성공. 다음 작업은 홈·잠금 화면 위젯이다.

## 검증 환경과 기존 제약

- 시뮬레이터 빌드 및 테스트는 아래 명령을 사용한다. 실제 API 응답에는 승인된 HTTPS 게이트웨이 구성이 필요하다. 기본 앱은 Mock 픽스처를 사용한다.
- App Group 공유, WidgetKit 홈·잠금 화면 갱신 및 배경 갱신 스케줄은 서명된 실기기에서 별도 확인한다. 일출·일몰, 기상특보 및 안개 관측은 현재 데이터 계약에 없다.

```sh
xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' CODE_SIGNING_ALLOWED=NO build
xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' CODE_SIGNING_ALLOWED=NO test
```
