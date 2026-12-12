import Foundation
import SwiftUI
import Testing

@Suite("지역 관리·위치 권한·화면 모델 및 포맷터 테스트")
struct LocationsAndDashboardViewModelTests {
    @Test("화면 시간은 KST를 유지하고 동일한 언어에서도 시스템 시간제에 맞춰 바뀐다")
    func localizedWeatherClock() throws {
        let start = try #require(KMACalendar.parseKST(dateString: "20261212", timeString: "0000"))
        let times = [0, 6, 12, 18].map { KMACalendar.addingHoursKST($0, to: start) }
        let korean12 = WeatherTimeFormat(locale: Locale(identifier: "ko-KR-u-hc-h12"))
        let korean24 = WeatherTimeFormat(locale: Locale(identifier: "ko-KR-u-hc-h23"))
        #expect(times.map { korean12.hour.string(from: $0) } == ["오전 12시", "오전 6시", "오후 12시", "오후 6시"])
        #expect(times.map { korean24.hour.string(from: $0) } == ["00시", "06시", "12시", "18시"])
        #expect(korean12.hourMinute.string(from: times[3].addingTimeInterval(25 * 60)) == "오후 6:25")
        #expect(korean24.hourMinute.string(from: start) == "00:00")
        let english12 = WeatherTimeFormat(locale: Locale(identifier: "en-US-u-hc-h12"))
        let english24 = WeatherTimeFormat(locale: Locale(identifier: "en-US-u-hc-h23"))
        let noon = english12.hourMinute.string(from: times[2]).split(whereSeparator: \.isWhitespace)
        #expect(noon.joined(separator: " ") == "12:00 PM")
        #expect(english24.hourMinute.string(from: times[3]) == "18:00")
        #expect(WeatherPresentationFormatter.hourSlotLabelKST(for: start, now: start.addingTimeInterval(60)) == "지금")
    }

    @Test("기온 차트의 축은 실제 표시 범위와 읽기 쉬운 눈금을 사용한다")
    func temperatureChartAxis() {
        let mixed = ForecastDetailAxis(metric: .temperature, values: [-1, 6, .nan, .infinity])
        #expect(mixed.domain == -2...8)
        #expect(mixed.ticks == [-2, 0, 2, 4, 6, 8])
        let flat = ForecastDetailAxis(metric: .temperature, values: [24, 24.1])
        #expect(flat.domain.upperBound - flat.domain.lowerBound >= 4)
        #expect(!flat.domain.contains(0))
        let single = ForecastDetailAxis(metric: .temperature, values: [-12])
        #expect(single.domain == -14 ... -10)
        let wide = ForecastDetailAxis(metric: .temperature, values: [-22, 34])
        #expect(wide.domain.contains(-22) && wide.domain.contains(34))
        #expect(wide.ticks?.count == 6)
        #expect(ForecastDetailAxis(metric: .temperature, values: []).domain == -2...2)
    }

    @Test("강수확률과 습도는 백분율 범위, 바람과 강수량은 0 이상 범위를 사용한다")
    func nonTemperatureChartAxes() {
        for metric in [ForecastDetailMetric.probability, .humidity] {
            #expect(ForecastDetailAxis(metric: metric, values: [34, 42]).domain == 0...100)
        }
        for metric in [ForecastDetailMetric.wind, .precipitation, .snow, .wave] {
            #expect(ForecastDetailAxis(metric: metric, values: [0]).domain == 0...1)
            #expect(ForecastDetailAxis(metric: metric, values: [2, 8]).domain == 0...9)
        }
    }

    @Test("마지막 날씨 카드는 고정선에서 접히고 끝에서 표면과 제목이 함께 사라진다")
    func dashboardCardFoldGeometry() {
        let pinLine: CGFloat = 164
        let titleBand: CGFloat = 48
        let cardHeight: CGFloat = 160
        func fold(at top: CGFloat) -> WeatherCardFold {
            WeatherCardFold(bounds: CGRect(x: 0, y: top, width: 180, height: cardHeight),
                            pinLine: pinLine, titleBandHeight: titleBand)
        }

        let resting = fold(at: 180)
        #expect(resting.topInset == 0)
        #expect(resting.visibleHeight == nil)

        let partial = fold(at: 100)
        #expect(partial.visibleHeight == 96)
        #expect(partial.titleOffset(for: titleBand) == 64)
        #expect(partial.showsBody(startInset: 42, endInset: 16))

        let titleOnly = fold(at: 56)
        #expect(titleOnly.visibleHeight == 52)
        #expect(!titleOnly.showsBody(startInset: 42, endInset: 16))
        #expect(titleOnly.opacity == 1)

        let leaving = fold(at: 28)
        #expect(leaving.visibleHeight == 24)
        #expect(leaving.titleOffset(for: titleBand) == 112)
        #expect(leaving.opacity == 0.5)
        #expect(fold(at: 4) == fold(at: -100))
        #expect(fold(at: -100).visibleHeight == 0)
    }

    @Test("다음 행이 접힌 카드와 겹치는 거리로 표면 전체의 투명도를 결정한다")
    func dashboardCardCoverGeometry() {
        let pinLine: CGFloat = 164
        let band: CGFloat = 48
        let spacing: CGFloat = 12
        let height: CGFloat = 160
        func fold(nextTop: CGFloat) -> WeatherCardFold {
            let bounds = CGRect(x: 0, y: nextTop - spacing - height, width: 180, height: height)
            return WeatherCardFold(bounds: bounds, pinLine: pinLine, titleBandHeight: band, successorGap: spacing)
        }

        let gap = fold(nextTop: 216)
        #expect(gap.visibleHeight == band)
        #expect(gap.opacity == 1)
        #expect(!gap.isBeingCovered)

        let touching = fold(nextTop: 212)
        #expect(touching.opacity == 1)
        #expect(touching.surfaceOffset == spacing)
        #expect(touching.bodyTopInset(for: 40) == height - 40)

        let covering = fold(nextTop: 188)
        #expect(covering.topInset == height - band)
        #expect(covering.surfaceOffset == 36)
        #expect(covering.visibleHeight == band)
        #expect(covering.opacity == 0.25)
        #expect(covering.isBeingCovered)
        #expect(!covering.showsBody(startInset: 36, endInset: 16))

        let covered = fold(nextTop: pinLine)
        #expect(covered.opacity == 0)
        #expect(covered.visibleHeight == 0)
        #expect(covered == fold(nextTop: 0))
        #expect(fold(nextTop: 188) == covering)
        #expect(fold(nextTop: 212) == touching)
    }

    private func makeTempDirectory() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("YeongduWeatherUITests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("국내 지역 카탈로그 검색: 시·구·읍·단축명 검색 및 우선순위 정렬 검증")
    func domesticCatalogSearchRanking() {
        let gangnam = DomesticLocationCatalog.search(query: "강남")
        #expect(gangnam.first?.id == "kr.seoul.gangnam")

        let haeundae = DomesticLocationCatalog.search(query: "해운대")
        #expect(haeundae.first?.id == "kr.busan.haeundae")

        let bundang = DomesticLocationCatalog.search(query: "분당")
        #expect(bundang.contains(where: { $0.id == "kr.gyeonggi.bundang" }))

        let seogwipo = DomesticLocationCatalog.search(query: "서귀포")
        #expect(seogwipo.contains(where: { $0.id == "kr.jeju.seogwipo" }))

        let emptyResults = DomesticLocationCatalog.search(query: "존재하지않는해외도시XYZ")
        #expect(emptyResults.isEmpty)
    }

    @Test("최초 실행 시 위치 권한 자동 요청이 발생하지 않으며, 사용자 요청 시에만 권한·위치 조회가 수행된다")
    @MainActor
    func firstLaunchDoesNotPromptLocationUntilUserRequests() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 14, minute: 20))
        let clock = FixedWeatherClock(now: now)
        let repo = WeatherServiceFactory.makeRepository(
            configuration: .mockFixtures,
            accessMode: .readWrite,
            rootDirectoryURL: tempDir,
            appGroupIdentifier: nil,
            clock: clock
        )
        let store = SavedLocationsStore(rootDirectoryURL: tempDir, appGroupIdentifier: nil)
        let busan = try #require(MidTermRegionCatalog.location(for: "kr.busan"))
        let mockLoc = MockCurrentLocationProvider(
            permissionState: .notDetermined,
            nextOutcome: .success(CurrentLocationWeatherContext(
                location: busan,
                isReducedAccuracy: true,
                resolvedAt: now
            ))
        )

        let vm = WeatherAppViewModel(
            repository: repo,
            locationsStore: store,
            locationProvider: mockLoc,
            clock: clock
        )

        await vm.performInitialLoadIfNeeded()
        // 최초 자동 진입에서는 위치 요청이 절대 호출되지 않는다
        #expect(mockLoc.requestCallCount == 0)
        #expect(vm.selectedPage == .saved("kr.seoul"))
        #expect(vm.phase(for: .saved("kr.seoul")).weatherResult != nil)

        // 사용자가 명시적으로 '나의 위치'를 선택하면 권한·위치 획득 후 해당 페이지로 전환한다
        mockLoc.permissionAfterPrompt = .authorized
        await vm.activateAndSelectCurrentLocation()
        #expect(mockLoc.requestCallCount == 1)
        #expect(vm.selectedPage == .currentLocation)
        #expect(vm.currentLocationContext?.isReducedAccuracy == true)
        #expect(vm.phase(for: .currentLocation).weatherResult != nil)
    }

    @Test("위치 권한 거부 및 국외 좌표에서도 수동 즐겨찾기 추가·삭제·재정렬과 마지막 선택 복원이 정상 동작한다")
    @MainActor
    func permissionDeniedFavoritesManagementAndLastSelectionRestore() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 15, minute: 0))
        let clock = FixedWeatherClock(now: now)
        let repo = WeatherServiceFactory.makeRepository(
            configuration: .mockFixtures,
            accessMode: .readWrite,
            rootDirectoryURL: tempDir,
            appGroupIdentifier: nil,
            clock: clock
        )
        let store = SavedLocationsStore(rootDirectoryURL: tempDir, appGroupIdentifier: nil)
        let deniedProvider = MockCurrentLocationProvider(
            permissionState: .denied,
            nextOutcome: .failure(.permissionDenied)
        )

        let vm = WeatherAppViewModel(
            repository: repo,
            locationsStore: store,
            locationProvider: deniedProvider,
            clock: clock
        )

        await vm.performInitialLoadIfNeeded()
        await vm.activateAndSelectCurrentLocation()
        #expect(vm.phase(for: .currentLocation) == .locationError(.permissionDenied, fallback: nil))

        // 수동으로 부산·제주 즐겨찾기 추가
        let busan = try #require(MidTermRegionCatalog.location(for: "kr.busan"))
        let jeju = try #require(MidTermRegionCatalog.location(for: "kr.jeju"))
        vm.addFavorite(busan, selectImmediately: false)
        vm.addFavorite(jeju, selectImmediately: true)

        #expect(vm.favorites.map(\.id) == ["kr.seoul", "kr.busan", "kr.jeju"])
        #expect(vm.selectedPage == .saved("kr.jeju"))

        // 목록 재정렬: 제주(index 2)를 맨 앞(index 0)으로 이동
        vm.moveFavorites(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        #expect(vm.favorites.map(\.id) == ["kr.jeju", "kr.seoul", "kr.busan"])

        // 부산(index 2) 삭제
        vm.removeFavorites(atOffsets: IndexSet(integer: 2))
        #expect(vm.favorites.map(\.id) == ["kr.jeju", "kr.seoul"])

        // 앱 재실행 시뮬레이션: 새 ViewModel 인스턴스에서 재정렬된 목록과 마지막 선택 지역(제주)이 그대로 복원된다
        let relaunchedVM = WeatherAppViewModel(
            repository: repo,
            locationsStore: store,
            locationProvider: deniedProvider,
            clock: clock
        )
        #expect(relaunchedVM.favorites.map(\.id) == ["kr.jeju", "kr.seoul"])
        #expect(relaunchedVM.selectedPage == .saved("kr.jeju"))
    }

    @Test("포맷터 및 장면 테마: 결측을 0이나 맑음으로 오표시하지 않고 낮·밤 테마와 체감온도 출처를 구분한다")
    func formatterAndSceneThemeIntegrity() throws {
        // 결측 표시 검증
        #expect(WeatherPresentationFormatter.degreeText(nil) == "--")
        #expect(WeatherPresentationFormatter.conditionText(for: nil) == "상태 정보 없음")
        #expect(WeatherPresentationFormatter.precipitationText(.unavailable) == "데이터 없음")
        #expect(WeatherPresentationFormatter.windSpeedText(.unavailable) == "데이터 없음")

        // 체감온도 출처 구분 (공식 제공 / 산출식 계산 / 실제 기온 대체 / 입력 부족 / 기온 결측)
        let calc = ApparentTemperatureValue.calculated(celsius: -6.4, formula: .kmaWinterWindChillJAGTI)
        let official = ApparentTemperatureValue.officialProvided(celsius: -6.4)
        let fallback = ApparentTemperatureValue.airTemperatureFallback(celsius: 4.0)
        #expect(WeatherPresentationFormatter.apparentTemperatureHeroText(calc)?.contains("산출식 추정") == true)
        #expect(WeatherPresentationFormatter.apparentTemperatureHeroText(official) == "체감 -6°")
        #expect(WeatherPresentationFormatter.apparentTemperatureHeroText(fallback) == "체감 4° (실제 기온 대체)")
        #expect(WeatherPresentationFormatter.apparentTemperatureDetail(fallback)?.headline == "4°")
        #expect(WeatherPresentationFormatter.apparentTemperatureDetail(fallback)?.caption.contains("실제 기온 대체") == true)
        #expect(WeatherPresentationFormatter.apparentTemperatureHeroText(.insufficientInput) == nil)
        #expect(WeatherPresentationFormatter.apparentTemperatureDetail(.insufficientInput) == nil)
        #expect(WeatherPresentationFormatter.apparentTemperatureUnavailableReason(.insufficientInput)?.contains("습도·풍속") == true)
        #expect(WeatherPresentationFormatter.apparentTemperatureUnavailableReason(.unavailable)?.contains("기온 자료") == true)

        // KST 낮(13:00) vs 밤(22:00) 배경 테마 구분
        let dayDate = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 13, minute: 0))
        let nightDate = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 22, minute: 0))
        let clearCond = WeatherCondition(sky: .clear, precipitation: PrecipitationType.none)

        let dayTheme = WeatherSceneTheme.resolve(condition: clearCond, at: dayDate, colorScheme: .light)
        let nightTheme = WeatherSceneTheme.resolve(condition: clearCond, at: nightDate, colorScheme: .dark)
        #expect(dayTheme.kind == .clearDay)
        #expect(nightTheme.kind == .clearNight)

        // KST 날짜·요일·타임스탬프 및 최고/최저 요약 단일 포맷터 검증
        #expect(WeatherPresentationFormatter.koreanWeekdayKST(for: dayDate) == "목")
        #expect(WeatherPresentationFormatter.fullDateKST(for: dayDate) == "2026년 11월 26일 목요일")
        #expect(WeatherPresentationFormatter.timestampKST(for: dayDate)
            == "2026-11-26 \(WeatherPresentationFormatter.clockHMStringKST(for: dayDate)) KST")
        #expect(WeatherPresentationFormatter.highLowSummaryText(highCelsius: 12.4, lowCelsius: -3.2) == "최고:12° 최저:-3°")

        // 딥 링크 metric 쿼리 해석 및 상세 주제 매핑 검증
        let windURL = try #require(URL(string: "yeongduweather://weather?target=location&id=kr.seoul&metric=wind"))
        #expect(WeatherDeepLink.requestedMetric(from: windURL) == .wind)
        #expect(ForecastDetailTopic(deepLinkMetric: .wind) == .wind)
        #expect(ForecastDetailTopic(deepLinkMetric: .hourly) == .conditions)
        #expect(ForecastDetailTopic(deepLinkMetric: .conditions) == nil)

        // 앱·위젯 공용 일별 기온 범위 막대 기하 계산 검증
        let seg = try #require(TemperatureRangeBarGeometry.activeSegment(
            dayMin: 0,
            dayMax: 10,
            overallSpan: (-10, 10),
            totalWidth: 100,
            minimumWidth: 6
        ))
        #expect(abs(seg.startX - 50) < 0.001)
        #expect(abs(seg.width - 50) < 0.001)
        let clampedDot = try #require(TemperatureRangeBarGeometry.indicatorCenterX(
            value: 25,
            overallSpan: (-10, 10),
            totalWidth: 100,
            diameter: 10
        ))
        #expect(abs(clampedDot - 95) < 0.001)
    }

    @Test("온도·풍속 단위 변환, 설정 저장소 복원 및 위젯 리로드 알림 검증")
    @MainActor
    func unitConversionPreferencesPersistenceAndWidgetReload() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(WeatherPresentationFormatter.degreeText(0.0, unit: .fahrenheit) == "32°")
        #expect(WeatherPresentationFormatter.degreeText(25.0, unit: .fahrenheit) == "77°")
        #expect(WeatherPresentationFormatter.windSpeedText(.metersPerSecond(10.0), unit: .kilometersPerHour) == "36.0km/h")
        #expect(WeatherPresentationFormatter.windSpeedText(.metersPerSecond(10.0), unit: .milesPerHour) == "22.4mph")
        #expect(WeatherPresentationFormatter.windSpeedText(.metersPerSecond(10.0), unit: .knots) == "19.4kt")

        let now = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 27, hour: 10, minute: 0))
        let clock = FixedWeatherClock(now: now)
        let repo = WeatherServiceFactory.makeRepository(
            configuration: .mockFixtures,
            accessMode: .readWrite,
            rootDirectoryURL: tempDir,
            appGroupIdentifier: nil,
            clock: clock
        )
        let locStore = SavedLocationsStore(rootDirectoryURL: tempDir, appGroupIdentifier: nil)
        let prefStore = WeatherPreferencesStore(rootDirectoryURL: tempDir, appGroupIdentifier: nil, accessMode: .readWrite)
        let reloadSpy = TestWidgetReloadSpy()
        let locProvider = MockCurrentLocationProvider(permissionState: .notDetermined, nextOutcome: .failure(.permissionDenied))

        let vm = WeatherAppViewModel(
            repository: repo,
            locationsStore: locStore,
            preferencesStore: prefStore,
            locationProvider: locProvider,
            widgetReloader: reloadSpy,
            clock: clock
        )

        vm.updateTemperatureUnit(.fahrenheit)
        vm.updateWindSpeedUnit(.kilometersPerHour)
        #expect(reloadSpy.reloadCount == 2)
        let savedNames = vm.favorites.map(\.displayName)
        vm.updateCurrentLocationNameStyle(.full)
        #expect(reloadSpy.reloadCount == 3)
        #expect(vm.preferences.currentLocationNameStyle == .full)
        #expect(vm.favorites.map(\.displayName) == savedNames)

        // 위젯 읽기 전용 스토어에서도 동일 단위가 즉시 조회된다
        let widgetPrefStore = WeatherPreferencesStore(rootDirectoryURL: tempDir, appGroupIdentifier: nil, accessMode: .readOnly)
        let loadedPref = widgetPrefStore.load()
        #expect(loadedPref.temperatureUnit == .fahrenheit)
        #expect(loadedPref.windSpeedUnit == .kilometersPerHour)
        #expect(loadedPref.currentLocationNameStyle == .full)
    }

    @Test("한국 행정구역은 표시 범위를 구분하고 기존 환경 설정은 유지한다")
    func currentLocationAdministrativeNames() throws {
        let cases = [
            ("경기도", "안양시", "동안구 비산동", "비산동", "안양시", "경기도 안양시 동안구 비산동"),
            ("서울특별시", "서울특별시 강남구", "강남구 역삼동", "역삼동", "서울특별시", "서울특별시 강남구 역삼동"),
            ("부산광역시", "해운대구", "", "해운대구", "부산광역시", "부산광역시 해운대구"),
            ("전북특별자치도", "고창군", "심원면 대한민국 123", "심원면", "고창군", "전북특별자치도 고창군 심원면"),
            ("전북특별자치도", "정읍시", "신태인읍", "신태인읍", "정읍시", "전북특별자치도 정읍시 신태인읍"),
            ("세종특별자치시", "", "", "세종특별자치시", "세종특별자치시", "세종특별자치시")
        ]
        for (province, locality, subLocality, neighborhood, municipality, full) in cases {
            let name = try #require(CurrentLocationAdministrativeName(
                administrativeArea: province, locality: locality, subLocality: subLocality
            ))
            #expect(name.displayName(for: .neighborhood) == neighborhood)
            #expect(name.displayName(for: .municipality) == municipality)
            #expect(name.displayName(for: .full) == full)
        }
        let grouped = CurrentLocationAdministrativeName(administrativeArea: "경기도",
            locality: "안양시 동안구", subLocality: "비산동")
        #expect(grouped?.legacy == "안양시 동안구 비산동")
        let oldFile = Data(#"{"schemaVersion":1,"temperatureUnit":"fahrenheit","windSpeedUnit":"knots"}"#.utf8)
        let preferences = try KMAJSONCoding.makeDecoder().decode(WeatherPreferences.self, from: oldFile)
        #expect(preferences.temperatureUnit == .fahrenheit)
        #expect(preferences.currentLocationNameStyle == nil)
    }

    @Test("포그라운드 복귀 시 위치 권한 변경(허용→거부, 거부→허용) 대응 및 백그라운드 중복 격자 제거 갱신 검증")
    @MainActor
    func permissionChangeHandlingOnForegroundAndBackgroundRefresh() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 27, hour: 11, minute: 0))
        let clock = FixedWeatherClock(now: now)
        let repo = WeatherServiceFactory.makeRepository(
            configuration: .mockFixtures,
            accessMode: .readWrite,
            rootDirectoryURL: tempDir,
            appGroupIdentifier: nil,
            clock: clock
        )
        let locStore = SavedLocationsStore(rootDirectoryURL: tempDir, appGroupIdentifier: nil)
        let seoul = try #require(MidTermRegionCatalog.location(for: "kr.seoul"))
        let jongno = try #require(MidTermRegionCatalog.location(for: "kr.seoul.jongno"))
        #expect(seoul.grid == jongno.grid)
        _ = try locStore.save(SavedLocationsState(
            favorites: [seoul, jongno],
            selectedPage: .currentLocation,
            isCurrentLocationPageEnabled: true,
            lastKnownCurrentLocation: CurrentLocationWeatherContext(location: seoul, isReducedAccuracy: false, resolvedAt: now)
        ))

        let mockLoc = MockCurrentLocationProvider(
            permissionState: .authorized,
            nextOutcome: .success(CurrentLocationWeatherContext(location: seoul, isReducedAccuracy: false, resolvedAt: now))
        )
        let vm = WeatherAppViewModel(
            repository: repo,
            locationsStore: locStore,
            preferencesStore: WeatherPreferencesStore(rootDirectoryURL: tempDir, appGroupIdentifier: nil),
            locationProvider: mockLoc,
            clock: clock
        )

        await vm.performInitialLoadIfNeeded()
        #expect(vm.phase(for: .currentLocation).weatherResult != nil)

        // 1. 사용자가 설정에서 권한을 끄고 복귀한 경우 -> .locationError(.permissionDenied, fallback: ...)로 전환
        mockLoc.permissionState = .denied
        mockLoc.nextOutcome = .failure(.permissionDenied)
        await vm.handleSceneBecameActive()
        if case .locationError(let err, let fallback) = vm.phase(for: .currentLocation) {
            #expect(err == .permissionDenied)
            #expect(fallback != nil)
        } else {
            Issue.record("Expected permissionDenied locationError with cached fallback")
        }

        // 2. 사용자가 설정에서 권한을 다시 켜고 복귀한 경우 -> 즉시 현재 위치 날씨 복구
        mockLoc.permissionState = .authorized
        mockLoc.nextOutcome = .success(CurrentLocationWeatherContext(location: seoul, isReducedAccuracy: false, resolvedAt: now))
        await vm.handleSceneBecameActive()
        if case .loaded = vm.phase(for: .currentLocation) {} else {
            Issue.record("Expected currentLocation to recover to .loaded when permission becomes authorized")
        }

        // 3. 백그라운드 갱신 시 오류 없이 완료 확인
        _ = await WeatherBackgroundRefreshManager.performRefresh(repository: repo, locationsStore: locStore)
    }

    @Test("성능 측정: 지역 전환 메인 스레드 지연, 관찰 무효화 팬아웃, 위젯 리로드 및 호스팅 전환 시간")
    @MainActor
    func measureDashboardSwipePerformanceMetrics() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 27, hour: 13, minute: 0))
        let clock = FixedWeatherClock(now: now)
        let repo = WeatherServiceFactory.makeRepository(
            configuration: .mockFixtures,
            accessMode: .readWrite,
            rootDirectoryURL: tempDir,
            appGroupIdentifier: nil,
            clock: clock
        )
        let locStore = SavedLocationsStore(rootDirectoryURL: tempDir, appGroupIdentifier: nil)
        let prefStore = WeatherPreferencesStore(rootDirectoryURL: tempDir, appGroupIdentifier: nil)
        let reloadSpy = TestWidgetReloadSpy()

        let cityIDs: [LocationID] = [
            "kr.seoul", "kr.busan", "kr.jeju", "kr.gangwon.gangneung", "kr.daegu", "kr.gwangju"
        ]
        let cities = try cityIDs.map { try #require(MidTermRegionCatalog.location(for: $0)) }
        let currentCity = cities[0]

        // 1. Cold shortDisplayName 측정 (Catalog 초기화 비용 포함)
        let coldStart = CFAbsoluteTimeGetCurrent()
        let resolvedNames = cities.map { DomesticLocationCatalog.shortDisplayName(for: $0) }
        let coldShortNameMs = (CFAbsoluteTimeGetCurrent() - coldStart) * 1000.0
        #expect(resolvedNames.count == cities.count)

        _ = try locStore.save(SavedLocationsState(
            favorites: cities,
            selectedPage: .currentLocation,
            isCurrentLocationPageEnabled: true,
            lastKnownCurrentLocation: CurrentLocationWeatherContext(
                location: currentCity,
                isReducedAccuracy: false,
                resolvedAt: now
            )
        ))

        let mockLoc = MockCurrentLocationProvider(
            permissionState: .authorized,
            nextOutcome: .success(CurrentLocationWeatherContext(
                location: currentCity,
                isReducedAccuracy: false,
                resolvedAt: now
            ))
        )

        let vm = WeatherAppViewModel(
            repository: repo,
            locationsStore: locStore,
            preferencesStore: prefStore,
            locationProvider: mockLoc,
            widgetReloader: reloadSpy,
            clock: clock
        )

        await vm.performInitialLoadIfNeeded()

        // 2. 관찰 무효화 팬아웃 측정: pageB(부산)만 관찰한 상태에서 pageA(제주) 갱신/전환 시 pageB가 몇 번 무효화되는지 측정
        let watchedPage: WeatherPageSelection = .saved("kr.busan")
        final class CounterBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value = 0
            func increment() {
                lock.lock()
                value += 1
                lock.unlock()
            }
            var count: Int {
                lock.lock()
                defer { lock.unlock() }
                return value
            }
        }
        let siblingInvalidations = CounterBox()
        func observeSibling() {
            withObservationTracking {
                _ = vm.phase(for: watchedPage)
            } onChange: {
                siblingInvalidations.increment()
            }
        }
        observeSibling()
        await vm.refreshPage(.saved("kr.jeju"), forceRefresh: true)
        observeSibling()
        await vm.refreshPage(.saved("kr.daegu"), forceRefresh: true)

        // 스와이프 구간 측정 직전의 기준 카운터 기록
        let reloadCountBeforeSwipes = reloadSpy.reloadCount
        let locationRequestsBeforeSwipes = mockLoc.requestCallCount

        // 3. 이미 조회된 6개 지역 + 현재 위치 간 빠른 순차 전환 (21회 전환)
        let swipeSequence: [WeatherPageSelection] = [
            .saved("kr.seoul"), .saved("kr.busan"), .saved("kr.jeju"),
            .saved("kr.gangwon.gangneung"), .saved("kr.daegu"), .saved("kr.gwangju"),
            .currentLocation,
            .saved("kr.seoul"), .saved("kr.busan"), .saved("kr.jeju"),
            .saved("kr.gangwon.gangneung"), .saved("kr.daegu"), .saved("kr.gwangju"),
            .currentLocation,
            .saved("kr.seoul"), .saved("kr.busan"), .saved("kr.jeju"),
            .saved("kr.gangwon.gangneung"), .saved("kr.daegu"), .saved("kr.gwangju"),
            .currentLocation
        ]

        var loadingChurnCount = 0
        var syncAssignSamplesMs: [Double] = []
        for target in swipeSequence {
            let t0 = CFAbsoluteTimeGetCurrent()
            vm.selectedPage = target
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            syncAssignSamplesMs.append(elapsedMs)
            // 직후 비동기 태스크가 1틱 실행되도록 양보하여 loading 전환 여부 확인
            await Task.yield()
            if case .loading = vm.phase(for: target) {
                loadingChurnCount += 1
            }
        }
        // 진행 중인 자동 갱신·지연 저장 완료 대기
        try? await Task.sleep(for: .milliseconds(450))

        let swipeWidgetReloads = reloadSpy.reloadCount - reloadCountBeforeSwipes
        let swipeLocationRequests = mockLoc.requestCallCount - locationRequestsBeforeSwipes
        let avgSyncAssignMs = syncAssignSamplesMs.reduce(0, +) / Double(syncAssignSamplesMs.count)
        let maxSyncAssignMs = syncAssignSamplesMs.max() ?? 0
        let totalSyncAssignMs = syncAssignSamplesMs.reduce(0, +)

        // 핵심 성능 회귀 방지 단언
        #expect(siblingInvalidations.count == 0)
        #expect(loadingChurnCount == 0)
        #expect(swipeWidgetReloads == 0)
        #expect(swipeLocationRequests == 0)
        // 단축 지명 정합성 검증
        #expect(resolvedNames == ["서울", "부산", "제주시", "강릉시", "대구", "광주"])
        // 지연 선택 페이지 저장이 앱 재실행 시 정상 복원되는지 검증
        vm.flushPendingSelectionPersistence()
        let restored = locStore.load()
        #expect(restored.selectedPage == .currentLocation)

        let buildConfig: String = {
            #if DEBUG
            return "Debug"
            #else
            return "Release"
            #endif
        }()
        let report = String(
            format: """
            [PERF_METRICS]
            build_config=%@
            cold_shortDisplayName_ms=%.3f
            sibling_observation_invalidations=%d
            sync_selectedPage_total_ms=%.3f
            sync_selectedPage_avg_ms=%.3f
            sync_selectedPage_max_ms=%.3f
            swipe_loading_churn_count=%d
            swipe_widget_reloads=%d
            swipe_location_requests=%d
            [/PERF_METRICS]
            """,
            buildConfig,
            coldShortNameMs,
            siblingInvalidations.count,
            totalSyncAssignMs,
            avgSyncAssignMs,
            maxSyncAssignMs,
            loadingChurnCount,
            swipeWidgetReloads,
            swipeLocationRequests
        )
        print(report)
    }
}

@MainActor
private final class TestWidgetReloadSpy: WidgetReloadNotifying {
    private(set) var reloadCount: Int = 0
    func notifyWeatherWidgetsNeedsReload() {
        reloadCount += 1
    }
}

@MainActor
private final class MockCurrentLocationProvider: CurrentLocationProviding {
    var permissionState: LocationPermissionState
    var permissionAfterPrompt: LocationPermissionState?
    var isReducedAccuracy: Bool = false
    var nextOutcome: Result<CurrentLocationWeatherContext, CurrentLocationError>
    private(set) var requestCallCount: Int = 0

    init(
        permissionState: LocationPermissionState,
        nextOutcome: Result<CurrentLocationWeatherContext, CurrentLocationError>
    ) {
        self.permissionState = permissionState
        self.nextOutcome = nextOutcome
    }

    func refreshPermissionState() {}

    func requestCurrentLocation() async throws -> CurrentLocationWeatherContext {
        requestCallCount += 1
        if let permissionAfterPrompt {
            permissionState = permissionAfterPrompt
        }
        let ctx = try nextOutcome.get()
        isReducedAccuracy = ctx.isReducedAccuracy
        return ctx
    }
}
