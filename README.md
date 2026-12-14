# 영두날씨

영두날씨는 기상청 자료로 국내 지역의 현재 날씨와 시간별·일별 예보를 보여주는 iPhone·iPad 앱입니다. SwiftUI로 만든 앱과 WidgetKit 위젯에서 현재 위치 또는 저장한 지역의 날씨를 확인할 수 있습니다.

## 앱 화면

| 날씨 대시보드 | 날짜별 상세 예보 |
| --- | --- |
| <img src="docs/screenshots/dashboard.png" alt="서울의 현재 기온, 시간별 예보, 10일 예보가 표시된 대시보드" width="280"> | <img src="docs/screenshots/forecast-detail.png" alt="날짜 선택기와 시간대별 기온 그래프가 표시된 상세 화면" width="280"> |

## 위젯

| 홈 화면용 | 잠금 화면용 |
| --- | --- |
| <img src="docs/screenshots/home-widgets.png" alt="소형, 중형, 대형 홈 화면 위젯" width="300"> | <img src="docs/screenshots/lock-screen-widgets.png" alt="인라인, 원형, 직사각형 잠금 화면 위젯" width="300"> |

홈 화면 위젯은 크기에 따라 현재 날씨와 시간별·일별 예보를 표시합니다. 잠금 화면 위젯은 인라인, 원형, 직사각형을 지원하며, 선택형 위젯에서 기온·강수확률·바람·습도 등 원하는 지표를 고를 수 있습니다.

앱 화면은 iPhone 18 Pro 시뮬레이터에서 예시 데이터로 캡처했습니다. 위젯 이미지도 같은 시뮬레이터에서 프로젝트의 위젯 뷰를 별도 미리보기 화면에 렌더링해 캡처했습니다.

## 실행하기

1. Xcode에서 `YeongduWeather.xcodeproj`를 엽니다.
2. `YeongduWeather` 스킴과 시뮬레이터를 선택하고 실행합니다.
3. 첫 실행의 **날씨 데이터 설정**에서 [공공데이터포털의 기상청 단기예보](https://www.data.go.kr/data/15084084/openapi.do) 활용신청으로 받은 일반 인증키를 등록합니다. 앱은 인증키를 기기의 Keychain에 보관합니다.

프로젝트 구조는 [ARCHITECTURE.md](ARCHITECTURE.md), 개발 현황은 [HANDOFF.md](HANDOFF.md)에서 확인할 수 있습니다.

[MIT 라이선스](LICENSE)
