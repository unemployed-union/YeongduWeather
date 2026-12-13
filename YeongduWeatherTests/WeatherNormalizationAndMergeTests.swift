import Foundation
import Testing

@Suite("실황·초단기·단기·중기 데이터 병합 및 공식 체감온도 검증 테스트")
struct WeatherNormalizationAndMergeTests {
    @Test("실황 하늘상태 예보 보완 출처 보존, 초단기+단기 동일 시각 결측 보완, 단기+중기 KST 날짜별 병합 검증")
    func mergeAllProductsPreservingProvenanceAndResolution() throws {
        let grid = try GridCoordinate.validated(nx: 60, ny: 127)
        let region = try #require(MidTermRegionCatalog.regionCode(for: "kr.seoul"))
        let now = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 8, minute: 20))

        let nowcastSlot = KMABaseSlot(
            product: .ultraShortNowcast,
            baseDate: "20261126",
            baseTime: "0800",
            issuedAt: KMACalendar.parseKST(dateString: "20261126", timeString: "0800")!,
            availableAt: KMACalendar.parseKST(dateString: "20261126", timeString: "0810")!
        )
        let ultraSlot = KMABaseSlot(
            product: .ultraShortForecast,
            baseDate: "20261126",
            baseTime: "0730",
            issuedAt: KMACalendar.parseKST(dateString: "20261126", timeString: "0730")!,
            availableAt: KMACalendar.parseKST(dateString: "20261126", timeString: "0745")!
        )
        let shortSlot = KMABaseSlot(
            product: .shortTermForecast,
            baseDate: "20261126",
            baseTime: "0500",
            issuedAt: KMACalendar.parseKST(dateString: "20261126", timeString: "0500")!,
            availableAt: KMACalendar.parseKST(dateString: "20261126", timeString: "0510")!
        )
        let midSlot = KMABaseSlot(
            product: .midTermLandForecast,
            baseDate: "20261126",
            baseTime: "0600",
            issuedAt: KMACalendar.parseKST(dateString: "20261126", timeString: "0600")!,
            availableAt: KMACalendar.parseKST(dateString: "20261126", timeString: "0610")!
        )

        // 실황: SKY 없음, 기온 3.0°C, 풍속 3.0m/s, 습도 60%
        let nowcastItems: [KMANowcastRawItem] = [
            .init(baseDate: "20261126", baseTime: "0800", category: "T1H", nx: 60, ny: 127, obsrValue: "3.0"),
            .init(baseDate: "20261126", baseTime: "0800", category: "REH", nx: 60, ny: 127, obsrValue: "60"),
            .init(baseDate: "20261126", baseTime: "0800", category: "PTY", nx: 60, ny: 127, obsrValue: "0"),
            .init(baseDate: "20261126", baseTime: "0800", category: "RN1", nx: 60, ny: 127, obsrValue: "0"),
            .init(baseDate: "20261126", baseTime: "0800", category: "WSD", nx: 60, ny: 127, obsrValue: "3.0"),
            .init(baseDate: "20261126", baseTime: "0800", category: "VEC", nx: 60, ny: 127, obsrValue: "315"),
        ]

        // 초단기예보: 08:00 및 09:00 슬롯 제공 (POP/SNO는 미제공)
        let ultraItems: [KMAForecastRawItem] = [
            .init(baseDate: "20261126", baseTime: "0730", category: "T1H", fcstDate: "20261126", fcstTime: "0800", fcstValue: "3.2", nx: 60, ny: 127),
            .init(baseDate: "20261126", baseTime: "0730", category: "SKY", fcstDate: "20261126", fcstTime: "0800", fcstValue: "3", nx: 60, ny: 127),
            .init(baseDate: "20261126", baseTime: "0730", category: "PTY", fcstDate: "20261126", fcstTime: "0800", fcstValue: "0", nx: 60, ny: 127),
            .init(baseDate: "20261126", baseTime: "0730", category: "T1H", fcstDate: "20261126", fcstTime: "0900", fcstValue: "4.5", nx: 60, ny: 127),
            .init(baseDate: "20261126", baseTime: "0730", category: "SKY", fcstDate: "20261126", fcstTime: "0900", fcstValue: "1", nx: 60, ny: 127),
            .init(baseDate: "20261126", baseTime: "0730", category: "PTY", fcstDate: "20261126", fcstTime: "0900", fcstValue: "0", nx: 60, ny: 127),
        ]

        // 단기예보:
        // - 2026-11-26 (오늘): 06:00 TMN(-1.0), 09:00 TMP(4.0, POP 20, SNO 적설없음), 15:00 TMX(9.0)
        // - 2026-11-29 (3일 후 경계일): 오전 슬롯과 TMN(0.0)만 있고 오후/TMX는 없음 -> 중기 3일 후 오후/taMax3으로 보완되는지 확인
        let shortItems: [KMAForecastRawItem] = [
            .init(baseDate: "20261126", baseTime: "0500", category: "TMP", fcstDate: "20261126", fcstTime: "0600", fcstValue: "-1", nx: 60, ny: 127),
            .init(baseDate: "20261126", baseTime: "0500", category: "TMN", fcstDate: "20261126", fcstTime: "0600", fcstValue: "-1.0", nx: 60, ny: 127),
            .init(baseDate: "20261126", baseTime: "0500", category: "SKY", fcstDate: "20261126", fcstTime: "0600", fcstValue: "1", nx: 60, ny: 127),

            .init(baseDate: "20261126", baseTime: "0500", category: "TMP", fcstDate: "20261126", fcstTime: "0900", fcstValue: "4.0", nx: 60, ny: 127),
            .init(baseDate: "20261126", baseTime: "0500", category: "SKY", fcstDate: "20261126", fcstTime: "0900", fcstValue: "4", nx: 60, ny: 127),
            .init(baseDate: "20261126", baseTime: "0500", category: "POP", fcstDate: "20261126", fcstTime: "0900", fcstValue: "20", nx: 60, ny: 127),
            .init(baseDate: "20261126", baseTime: "0500", category: "SNO", fcstDate: "20261126", fcstTime: "0900", fcstValue: "적설없음", nx: 60, ny: 127),

            .init(baseDate: "20261126", baseTime: "0500", category: "TMP", fcstDate: "20261126", fcstTime: "1500", fcstValue: "9.0", nx: 60, ny: 127),
            .init(baseDate: "20261126", baseTime: "0500", category: "TMX", fcstDate: "20261126", fcstTime: "1500", fcstValue: "9.5", nx: 60, ny: 127),
            .init(baseDate: "20261126", baseTime: "0500", category: "SKY", fcstDate: "20261126", fcstTime: "1500", fcstValue: "3", nx: 60, ny: 127),
            .init(baseDate: "20261126", baseTime: "0500", category: "POP", fcstDate: "20261126", fcstTime: "1500", fcstValue: "30", nx: 60, ny: 127),

            // 3일 후(2026-11-29) 오전까지만 단기 제공
            .init(baseDate: "20261126", baseTime: "0500", category: "TMP", fcstDate: "20261129", fcstTime: "0600", fcstValue: "0.0", nx: 60, ny: 127),
            .init(baseDate: "20261126", baseTime: "0500", category: "TMN", fcstDate: "20261129", fcstTime: "0600", fcstValue: "0.0", nx: 60, ny: 127),
            .init(baseDate: "20261126", baseTime: "0500", category: "SKY", fcstDate: "20261129", fcstTime: "0600", fcstValue: "1", nx: 60, ny: 127),
            .init(baseDate: "20261126", baseTime: "0500", category: "POP", fcstDate: "20261129", fcstTime: "0600", fcstValue: "10", nx: 60, ny: 127),
        ]

        // 중기육상: 3일 후(11-29) 및 4일 후(11-30, 오전 맑음 10% / 오후 흐리고 비 70% 서로 다름!)
        let midLand = KMAMidLandRawItem(
            regId: region.landRegId,
            dayEntries: [
                3: .init(dayOffset: 3, morningWeather: "맑음", afternoonWeather: "구름많음", allDayWeather: nil, morningRainProb: 10, afternoonRainProb: 30, allDayRainProb: nil),
                4: .init(dayOffset: 4, morningWeather: "맑음", afternoonWeather: "흐리고 비", allDayWeather: nil, morningRainProb: 10, afternoonRainProb: 70, allDayRainProb: nil),
                8: .init(dayOffset: 8, morningWeather: nil, afternoonWeather: nil, allDayWeather: "구름많음", morningRainProb: nil, afternoonRainProb: nil, allDayRainProb: 20),
            ]
        )

        let midTemp = KMAMidTemperatureRawItem(
            regId: region.temperatureRegId,
            dayTemperatures: [
                3: .init(dayOffset: 3, minCelsius: -1, minLowMargin: 1, minHighMargin: 1, maxCelsius: 8, maxLowMargin: 1, maxHighMargin: 2),
                4: .init(dayOffset: 4, minCelsius: 2, minLowMargin: 1, minHighMargin: 1, maxCelsius: 11, maxLowMargin: 1, maxHighMargin: 1),
                8: .init(dayOffset: 8, minCelsius: -3, minLowMargin: 2, minHighMargin: 2, maxCelsius: 5, maxLowMargin: 2, maxHighMargin: 2),
            ]
        )

        let collected = KMACollectedPayloads(
            grid: grid,
            midTermRegion: region,
            generatedAt: now,
            nowcast: .success(.init(slot: nowcastSlot, fetchedAt: now, isMockData: false, value: nowcastItems)),
            ultraShortForecast: .success(.init(slot: ultraSlot, fetchedAt: now, isMockData: false, value: ultraItems)),
            shortTermForecast: .success(.init(slot: shortSlot, fetchedAt: now, isMockData: false, value: shortItems)),
            midLandForecast: .success(.init(slot: midSlot, fetchedAt: now, isMockData: false, value: midLand)),
            midTemperatureForecast: .success(.init(slot: midSlot, fetchedAt: now, isMockData: false, value: midTemp)),
            midOutlook: .success(.init(slot: midSlot, fetchedAt: now, isMockData: false, value: .init(wfSv: "중기 전망 요약")))
        )

        let snapshot = KMAWeatherNormalizer.normalize(collected)
        #expect(snapshot.containsMockData == false)

        // 1. 현재 날씨 검증: 기온은 실황(3.0°C), 하늘상태는 초단기예보(구름많음)에서 보완되고 출처가 분리 보존됨
        let current = try #require(snapshot.current)
        #expect(current.temperatureCelsius == 3.0)
        #expect(current.provenance.product == .ultraShortNowcast)
        #expect(current.condition.sky == .partlyCloudy)
        #expect(current.condition.skyProvenance?.product == .ultraShortForecast)
        #expect(current.wind.cardinalDirection == .NW)

        // 2. 시간별 09:00 슬롯 검증: 초단기(4.5°C, 맑음)가 단기(4.0°C, 흐림)보다 우선하되, 초단기에 빠진 POP(20%)/SNO는 단기에서 보완됨
        let slot0900Date = try #require(KMACalendar.parseKST(dateString: "20261126", timeString: "0900"))
        let slot0900 = try #require(snapshot.hourly.first(where: { $0.validAt == slot0900Date }))
        #expect(slot0900.primaryProvenance.product == .ultraShortForecast)
        #expect(slot0900.temperatureCelsius == 4.5)
        #expect(slot0900.condition.sky == .clear)
        #expect(slot0900.precipitationProbabilityPercent == 20)
        #expect(slot0900.hourlySnowfall == SnowfallAmount.none)
        #expect(slot0900.supplementedFields.contains(where: { $0.field == .precipitationProbability && $0.provenance.product == .shortTermForecast }))

        // 3. 일별 오늘(11-26): 공식 TMN(-1.0) / TMX(9.5) 및 5km 격자 해상도 유지
        let day0 = try #require(snapshot.daily.first(where: { $0.dateKST == "2026-11-26" }))
        #expect(day0.resolution == .grid5km(grid))
        #expect(day0.minTemperature?.valueCelsius == -1.0)
        #expect(day0.minTemperature?.source == .shortTermDailyExtrema)
        #expect(day0.maxTemperature?.valueCelsius == 9.5)
        #expect(day0.maxTemperature?.source == .shortTermDailyExtrema)

        // 4. 경계일(11-29): 단기 TMN(0.0)과 오전 상태는 격자 우선, 누락된 오후 상태와 최고기온(8°C)은 중기에서 보완되어 merged 해상도 표기
        let day3 = try #require(snapshot.daily.first(where: { $0.dateKST == "2026-11-29" }))
        #expect(day3.resolution == .mergedGridAndRegional(grid: grid, landRegId: region.landRegId, temperatureRegId: region.temperatureRegId))
        #expect(day3.minTemperature?.valueCelsius == 0.0)
        #expect(day3.minTemperature?.source == .shortTermDailyExtrema)
        #expect(day3.maxTemperature?.valueCelsius == 8.0)
        #expect(day3.maxTemperature?.source == .midTermRegional(temperatureRegId: region.temperatureRegId))

        // 5. 중기 전용일(11-30): 오전(맑음 10%)과 오후(흐리고 비 70%)가 독립 보존됨
        let day4 = try #require(snapshot.daily.first(where: { $0.dateKST == "2026-11-30" }))
        #expect(day4.resolution == .regionalMidTerm(landRegId: region.landRegId, temperatureRegId: region.temperatureRegId))
        #expect(day4.morning?.condition.sky == .clear)
        #expect(day4.morning?.precipitationProbabilityPercent == 10)
        #expect(day4.afternoon?.condition.sky == .overcast)
        #expect(day4.afternoon?.condition.precipitation == .rain)
        #expect(day4.afternoon?.precipitationProbabilityPercent == 70)
        #expect(day4.maxPrecipitationProbabilityPercent == 70)
    }

    @Test("당일 TMN·TMX는 02시 공식 예보와 같은 날짜 캐시로 보완하며 부분 시간열은 사용하지 않는다")
    func todaysExtremaUseOnlyValidOfficialFallbackOrCompleteHours() throws {
        let grid = try GridCoordinate.validated(nx: 58, ny: 83)
        let now = try #require(KMACalendar.parseKST(dateString: "20261201", timeString: "2020"))
        let calculator = KMABaseTimeCalculator()
        let latest = calculator.latestAvailableSlot(for: .shortTermForecast, at: now)
        let morning = try #require(calculator.availableMorningExtremaSlot(at: now))

        func row(_ slot: KMABaseSlot, _ category: String, _ time: String, _ value: String) -> KMAForecastRawItem {
            .init(baseDate: slot.baseDate, baseTime: slot.baseTime, category: category,
                  fcstDate: slot.baseDate, fcstTime: time, fcstValue: value, nx: grid.nx, ny: grid.ny)
        }

        // 오전과 오후에 걸친 13개의 값도 하루를 모두 덮지 않는다.
        let partial = (8...20).map { row(latest, "TMP", String(format: "%02d00", $0), "5") }
        let newest = KMACollectedPayloads.TimedPayload(slot: latest, fetchedAt: now, isMockData: false, value: partial)
        let earlier = KMACollectedPayloads.TimedPayload(slot: morning, fetchedAt: now, isMockData: false, value: [
            row(morning, "TMN", "0600", "-3.5"), row(morning, "TMX", "1500", "12"),
        ])
        let collected = KMACollectedPayloads(grid: grid, midTermRegion: nil, generatedAt: now,
                                             nowcast: .failure(.noData), ultraShortForecast: .failure(.noData),
                                             shortTermForecast: .success(newest),
                                             midLandForecast: .failure(.noData), midTemperatureForecast: .failure(.noData))
        let missing = try #require(KMAWeatherNormalizer.normalize(collected).daily.first)
        #expect(missing.minTemperature == nil)
        #expect(missing.maxTemperature == nil)
        #expect(KMAWeatherNormalizer.needsEarlierDailyExtrema(newest, cachedToday: nil, on: now))

        let restored = try #require(KMAWeatherNormalizer.normalize(collected, earlierShortTerm: earlier).daily.first)
        #expect(restored.minTemperature?.valueCelsius == -3.5)
        #expect(restored.maxTemperature?.valueCelsius == 12)
        #expect(restored.minTemperature?.source == .shortTermDailyExtrema)
        #expect(restored.maxTemperature?.provenance.issuedAt == morning.issuedAt)
        #expect(!KMAWeatherNormalizer.needsEarlierDailyExtrema(newest, cachedToday: restored, on: now))
        #expect(KMAWeatherNormalizer.normalize(collected, cachedToday: restored).daily.first == restored)
        #expect(calculator.availableMorningExtremaSlot(at: KMACalendar.addingDaysKST(1, to: KMACalendar.startOfDayKST(for: now))) == nil)
    }

    @Test("육상과 기온 발표 날짜가 다를 때 각 회차의 유효일로 병합한다")
    func midTermCyclesUseIndependentKSTDates() throws {
        let grid = try GridCoordinate.validated(nx: 58, ny: 83)
        let region = try #require(MidTermRegionCatalog.regionCode(forAdministrativeCode: "5218000000"))
        let now = try #require(KMACalendar.parseKST(dateString: "20261126", timeString: "0630"))
        let calculator = KMABaseTimeCalculator()
        let landSlot = calculator.latestAvailableSlot(for: .midTermLandForecast, at: now)
        let tempSlot = calculator.previousSlot(before: calculator.latestAvailableSlot(for: .midTermTemperatureForecast, at: now))
        let land = KMAMidLandRawItem(regId: region.landRegId, dayEntries: [
            4: .init(dayOffset: 4, morningWeather: "맑음", afternoonWeather: "흐리고 비", allDayWeather: nil,
                     morningRainProb: 10, afternoonRainProb: 65, allDayRainProb: nil),
        ])
        let temperature = KMAMidTemperatureRawItem(regId: region.temperatureRegId, dayTemperatures: [
            4: .init(dayOffset: 4, minCelsius: 1, minLowMargin: nil, minHighMargin: nil,
                     maxCelsius: 10, maxLowMargin: nil, maxHighMargin: nil),
            5: .init(dayOffset: 5, minCelsius: 2, minLowMargin: nil, minHighMargin: nil,
                     maxCelsius: 15, maxLowMargin: nil, maxHighMargin: nil),
        ])
        let collected = KMACollectedPayloads(grid: grid, midTermRegion: region, generatedAt: now,
                                             nowcast: .failure(.noData), ultraShortForecast: .failure(.noData),
                                             shortTermForecast: .failure(.noData),
                                             midLandForecast: .success(.init(slot: landSlot, fetchedAt: now, isMockData: false, value: land)),
                                             midTemperatureForecast: .success(.init(slot: tempSlot, fetchedAt: now, isMockData: false, value: temperature)))
        let days = KMAWeatherNormalizer.normalize(collected).daily
        #expect(days.map(\.dateKST) == ["2026-11-29", "2026-11-30"])
        #expect(days.first?.maxTemperature?.valueCelsius == 10)
        #expect(days.first?.morning == nil)
        #expect(days.last?.morning?.condition.sky == .clear)
        #expect(days.last?.maxTemperature?.valueCelsius == 15)
        #expect(days.last?.maxPrecipitationProbabilityPercent == 65)
    }

    @Test("기상청 여름철·겨울철 체감온도 공식 계산값, 실제 기온 대체 추정값, 입력 부족 및 기온 결측 상태 구분 검증")
    func apparentTemperatureSeasonalFormulasAndDistinction() throws {
        // 1. 여름철 (7월 KST): Ta = 33.0°C, RH = 70%
        let julyDate = try #require(KMACalendar.makeDateKST(year: 2026, month: 7, day: 20, hour: 14, minute: 0))
        let summerVal = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: 33.0,
            humidityPercent: 70,
            windSpeed: .metersPerSecond(2.0),
            at: julyDate
        )
        #expect(summerVal.isCalculatedEstimate == true)
        #expect(summerVal.isAirTemperatureFallback == false)
        if case .calculated(let celsius, let formula) = summerVal {
            #expect(formula == .kmaSummerWetBulbStull)
            #expect(celsius > 33.0 && celsius < 37.0)
        } else {
            Issue.record("Expected summer calculated apparent temperature")
        }

        // 여름철 습도 결측 시 0%로 임의 처리하지 않고 입력 데이터 부족(.insufficientInput) 반환
        let summerMissingHumidity = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: 30.0,
            humidityPercent: nil,
            windSpeed: .metersPerSecond(2.0),
            at: julyDate
        )
        #expect(summerMissingHumidity == .insufficientInput)
        #expect(summerMissingHumidity.celsiusValue == nil)

        // 여름철 Stull 유효 범위 밖(극저습 2% 등)이지만 기온·습도 입력이 모두 유효하면 실제 기온 대체값 반환
        let summerDryFallback = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: 24.0,
            humidityPercent: 2,
            windSpeed: .metersPerSecond(1.5),
            at: julyDate
        )
        #expect(summerDryFallback == .airTemperatureFallback(celsius: 24.0))

        // 2. 겨울철 (1월 KST): 영하 기온 및 m/s -> km/h(×3.6) 단위 변환 정밀 검증
        // Ta = -5.0°C, V = 5.0 m/s (18.0 km/h) -> JAG/TI 공식 정밀값 -11.2°C
        let janDate = try #require(KMACalendar.makeDateKST(year: 2026, month: 1, day: 15, hour: 7, minute: 0))
        let winterVal = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: -5.0,
            humidityPercent: 45,
            windSpeed: .metersPerSecond(5.0),
            at: janDate
        )
        if case .calculated(let celsius, let formula) = winterVal {
            #expect(formula == .kmaWinterWindChillJAGTI)
            #expect(celsius == -11.2)
        } else {
            Issue.record("Expected winter wind chill calculated value")
        }

        // 겨울철 경계값: 정확히 Ta = 10.0°C, V = 1.3 m/s (4.68 km/h) -> 공식 산출식 적용 대상
        let boundaryWinter = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: 10.0,
            humidityPercent: 50,
            windSpeed: .metersPerSecond(1.3),
            at: janDate
        )
        #expect(boundaryWinter == .calculated(celsius: 9.9, formula: .kmaWinterWindChillJAGTI))

        // 3. 겨울철 공식 적용 범위 밖이나 입력 데이터가 정상 존재하는 경우 -> 실제 기온 대체 추정값(.airTemperatureFallback)
        // 3-a) 풍속 1.3 m/s 미만 (0.8 m/s)
        let calmWinter = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: 4.0,
            humidityPercent: 50,
            windSpeed: .metersPerSecond(0.8),
            at: janDate
        )
        #expect(calmWinter == .airTemperatureFallback(celsius: 4.0))
        #expect(calmWinter.isCalculatedEstimate == false)
        #expect(calmWinter.isAirTemperatureFallback == true)

        // 3-b) 풍속 0.0 m/s 및 영하 기온 (공식 다항식을 억지 대입하면 양수가 되므로 반드시 실제 기온 대체)
        let zeroWindSubzero = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: -3.5,
            humidityPercent: 55,
            windSpeed: .metersPerSecond(0.0),
            at: janDate
        )
        #expect(zeroWindSubzero == .airTemperatureFallback(celsius: -3.5))
        #expect(zeroWindSubzero.celsiusValue == -3.5)

        // 3-c) 기온 10°C 초과 (14.0°C, 풍속 4.0 m/s)
        let mildNovember = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: 14.0,
            humidityPercent: 50,
            windSpeed: .metersPerSecond(4.0),
            at: KMACalendar.makeDateKST(year: 2026, month: 11, day: 10, hour: 14, minute: 0)!
        )
        #expect(mildNovember == .airTemperatureFallback(celsius: 14.0))

        // 4. 계절 전환 경계 검증 (4월 30일 23시 겨울 -> 5월 1일 00시 여름 / 9월 30일 23시 여름 -> 10월 1일 00시 겨울)
        let aprilEnd = try #require(KMACalendar.makeDateKST(year: 2026, month: 4, day: 30, hour: 23, minute: 0))
        let mayStart = try #require(KMACalendar.makeDateKST(year: 2026, month: 5, day: 1, hour: 0, minute: 0))
        let septEnd = try #require(KMACalendar.makeDateKST(year: 2026, month: 9, day: 30, hour: 23, minute: 0))
        let octStart = try #require(KMACalendar.makeDateKST(year: 2026, month: 10, day: 1, hour: 0, minute: 0))

        let aprilResult = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: 9.0, humidityPercent: 75, windSpeed: .metersPerSecond(3.0), at: aprilEnd
        )
        let mayResult = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: 18.0, humidityPercent: 75, windSpeed: .unavailable, at: mayStart
        )
        let septResult = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: 22.0, humidityPercent: 70, windSpeed: .unavailable, at: septEnd
        )
        let octResult = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: 8.0, humidityPercent: 70, windSpeed: .metersPerSecond(2.5), at: octStart
        )
        if case .calculated(_, .kmaWinterWindChillJAGTI) = aprilResult {} else { Issue.record("Expected winter formula on April 30") }
        if case .calculated(_, .kmaSummerWetBulbStull) = mayResult {} else { Issue.record("Expected summer formula on May 1") }
        if case .calculated(_, .kmaSummerWetBulbStull) = septResult {} else { Issue.record("Expected summer formula on Sept 30") }
        if case .calculated(_, .kmaWinterWindChillJAGTI) = octResult {} else { Issue.record("Expected winter formula on Oct 1") }

        // 5. 풍속 누락·정성 풍속 vs 기온 결측 구분 (누락된 풍속을 0m/s로 처리하지 않음)
        let missingWind = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: 3.0, humidityPercent: 50, windSpeed: .unavailable, at: janDate
        )
        let qualitativeWind = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: 3.0, humidityPercent: 50, windSpeed: .qualitative("약"), at: janDate
        )
        let missingTemp = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: nil, humidityPercent: 50, windSpeed: .metersPerSecond(2.0), at: janDate
        )
        #expect(missingWind == .insufficientInput)
        #expect(qualitativeWind == .insufficientInput)
        #expect(missingTemp == .unavailable)
        #expect(missingWind.celsiusValue == nil)
        #expect(missingTemp.celsiusValue == nil)

        // 6. 공식 제공값과의 타입 구분
        let official = ApparentTemperatureValue.officialProvided(celsius: -8.0)
        #expect(official.isOfficialProvided == true)
        #expect(official.isCalculatedEstimate == false)
        #expect(official.isAirTemperatureFallback == false)
        #expect(official != winterVal)
    }
}

extension WeatherNormalizationAndMergeTests {
    @Test("늦은 발표에도 당일 실측과 10일 KST 범위를 보존한다")
    func lateCycleDailyWindow() throws {
        let now = try #require(KMACalendar.parseKST(dateString: "20261231", timeString: "2330"))
        let grid = try GridCoordinate.validated(nx: 60, ny: 127)
        let calculator = KMABaseTimeCalculator()
        let observed = calculator.latestAvailableSlot(for: .ultraShortNowcast, at: now)
        let short = calculator.latestAvailableSlot(for: .shortTermForecast, at: now)
        let midnight = KMAForecastRawItem(baseDate: short.baseDate, baseTime: short.baseTime, category: "SKY",
                                          fcstDate: "20270101", fcstTime: "0000", fcstValue: "3", nx: 60, ny: 127)
        let observation = [
            KMANowcastRawItem(baseDate: observed.baseDate, baseTime: observed.baseTime, category: "T1H", nx: 60, ny: 127, obsrValue: "2"),
            KMANowcastRawItem(baseDate: observed.baseDate, baseTime: observed.baseTime, category: "PTY", nx: 60, ny: 127, obsrValue: "1")
        ]
        let normalized = KMAWeatherNormalizer.normalize(.init(
            grid: grid, midTermRegion: nil, generatedAt: now,
            nowcast: .success(.init(slot: observed, fetchedAt: now, isMockData: true, value: observation)),
            ultraShortForecast: .failure(.noData),
            shortTermForecast: .success(.init(slot: short, fetchedAt: now, isMockData: true, value: [midnight]))
        ))
        let first = try #require(normalized.daily.first)
        #expect(normalized.daily.map(\.dateKST) == ["2026-12-31"])
        #expect(first.allDayCondition?.representativeSummary == .rain)
        #expect(first.allDayCondition?.sky == nil)
        #expect(first.minTemperature == nil && first.maxTemperature == nil)

        let batch = (-1...11).reversed().map { offset in
            let start = KMACalendar.addingDaysKST(offset, to: first.startOfDayKST)
            return DailyForecast(dateKST: KMACalendar.isoDateStringKST(for: start), startOfDayKST: start,
                resolution: first.resolution, minTemperature: nil, maxTemperature: nil, morning: nil,
                afternoon: nil, allDayCondition: first.allDayCondition, maxPrecipitationProbabilityPercent: nil,
                provenances: first.provenances)
        }
        let snapshot = WeatherSnapshot(grid: grid, midTermRegion: nil, generatedAt: now, current: normalized.current,
            hourly: normalized.hourly, daily: batch + [first], midTermOutlook: nil, sectionStatuses: normalized.sectionStatuses)
        let days = WeatherFreshnessPolicy.evaluate(snapshot: snapshot, at: now, lastRefreshSucceeded: true).upcomingDailyForecasts
        #expect(days.count == 10)
        #expect(days.first?.dateKST == "2026-12-31")
        #expect(days.last?.dateKST == "2027-01-09")
    }

    @Test("상세 화면은 KST 경계와 일별 전용 예보를 보존한다")
    func forecastDetailDateBucketsAndDailyOnly() throws {
        let reference = try #require(KMACalendar.parseKST(dateString: "20240229", timeString: "2330"))
        let today = KMACalendar.startOfDayKST(for: reference)
        let tomorrow = KMACalendar.addingDaysKST(1, to: today)
        let future = KMACalendar.addingDaysKST(6, to: today)
        let grid = try GridCoordinate.validated(nx: 60, ny: 127)
        let provenance = DataProvenance(product: .shortTermForecast, issuedAt: reference, validAt: tomorrow, fetchedAt: reference)
        let forecast = HourlyForecast(
            validAt: tomorrow, temperatureCelsius: 1, apparentTemperature: .unavailable,
            condition: WeatherCondition(sky: .overcast), precipitationProbabilityPercent: 20,
            hourlyPrecipitation: .underMillimeters(1), hourlySnowfall: .unavailable,
            humidityPercent: nil, wind: WindVector(), primaryProvenance: provenance
        )
        let day = DailyForecast(
            dateKST: KMACalendar.isoDateStringKST(for: future), startOfDayKST: future,
            resolution: .regionalMidTerm(landRegId: "11B00000", temperatureRegId: "11B10101"),
            minTemperature: nil, maxTemperature: nil,
            morning: HalfDayForecast(condition: WeatherCondition(sky: .clear), precipitationProbabilityPercent: 10),
            afternoon: nil, allDayCondition: nil, maxPrecipitationProbabilityPercent: 10, provenances: []
        )
        let snapshot = WeatherSnapshot(grid: grid, midTermRegion: nil, generatedAt: reference,
                                       current: nil, hourly: [forecast], daily: [day], midTermOutlook: nil,
                                       sectionStatuses: .init(current: .unavailable(reason: .noData),
                                                              hourly: .available, daily: .available,
                                                              midTermOutlook: .unavailable(reason: .noData)))
        let result = WeatherLoadResult(snapshot: snapshot,
            freshness: WeatherFreshnessPolicy.evaluate(snapshot: snapshot, at: reference, lastRefreshSucceeded: false),
            source: .diskCache, nextSuggestedRefreshAt: reference)
        let data = ForecastDetailData(result: result)
        let yesterday = KMACalendar.addingDaysKST(-1, to: today)
        #expect(data.dateOptions == [yesterday, today, tomorrow, future])
        #expect(!data.day(at: yesterday).hasData)
        #expect(KMACalendar.isoDateStringKST(for: tomorrow) == "2024-03-01")
        #expect(data.day(at: future).hasData)
        #expect(data.day(at: future).hourly.isEmpty)
        #expect(data.day(at: future).samples(for: .temperature, preferences: WeatherPreferences()).isEmpty)
        #expect(data.day(at: tomorrow).samples(for: .precipitation, preferences: WeatherPreferences()).isEmpty)
        #expect(data.day(at: tomorrow).samples(for: .probability, preferences: WeatherPreferences()).isEmpty)
        #expect(!data.day(at: tomorrow).hasData)
        let bounded = ForecastDetailDay(start: today, daily: nil, hourly: [forecast], observation: nil, today: today)
        #expect(bounded.samples(for: .temperature, preferences: .default).isEmpty)
        let currentDay = ForecastDetailDay(start: tomorrow, daily: nil, hourly: [forecast], observation: nil, today: tomorrow)
        #expect(currentDay.samples(for: .temperature, preferences: .default).count == 1)
        let dailyFallback = ForecastDetailDay(start: tomorrow, daily: day, hourly: [forecast, forecast], observation: nil, today: today)
        #expect(dailyFallback.hourly.isEmpty)
        #expect(dailyFallback.availability(for: .probability, preferences: .default) == .daily)
        #expect(data.isSaved)
        #expect(data.updatedAt == snapshot.generatedAt)
        #expect(data.day(at: future).availability(for: .probability, preferences: .default) == .daily)
        #expect(data.day(at: future).availability(for: .humidity, preferences: .default) == .unavailable)
        #expect(data.day(at: tomorrow).availability(for: .precipitation, preferences: .default) == .unavailable)
        #expect(data.supports(.probability, preferences: .default))
        #expect(!data.supports(.precipitation, preferences: .default))
        #expect(!data.supports(.humidity, preferences: .default))
        #expect(!data.supports(.sunrise, preferences: .default))
    }

    @Test("상세 차트는 결측을 건너뛰고 인접한 관측과 예보는 같은 시간 경계에서 잇는다")
    func forecastDetailChartSeriesAndSelection() throws {
        let now = try #require(KMACalendar.parseKST(dateString: "20261231", timeString: "2030"))
        let day = KMACalendar.startOfDayKST(for: now)
        let end = KMACalendar.addingDaysKST(1, to: day)
        let observedAt = day.addingTimeInterval(20 * 3600)
        let provenance = DataProvenance(product: .ultraShortNowcast, issuedAt: observedAt, validAt: observedAt, fetchedAt: now)
        let observation = CurrentConditions(observedAt: observedAt, temperatureCelsius: 5,
            apparentTemperature: .calculated(celsius: 3, formula: .kmaWinterWindChillJAGTI),
            humidityPercent: nil, precipitationType: nil, hourlyPrecipitation: .none,
            wind: WindVector(), condition: WeatherCondition(sky: .clear), provenance: provenance)
        let forecasts = [17, 18, 20, 21, 22].map { hour in
            HourlyForecast(validAt: day.addingTimeInterval(Double(hour) * 3600), temperatureCelsius: 4,
                apparentTemperature: .unavailable, condition: WeatherCondition(sky: .clear),
                precipitationProbabilityPercent: 0, hourlyPrecipitation: .unavailable,
                hourlySnowfall: .unavailable, humidityPercent: nil, wind: WindVector(),
                primaryProvenance: DataProvenance(product: .shortTermForecast, issuedAt: day, fetchedAt: now))
        }
        let detail = ForecastDetailDay(start: day, daily: nil, hourly: forecasts, observation: observation)
        let preferences = WeatherPreferences()
        let samples = detail.samples(for: .temperature, preferences: preferences)
        let groups = ForecastDetailSeries.make(from: samples, now: now)
        #expect(groups.map { $0.points.count } == [2, 2, 3])
        #expect(groups.map(\.isPast) == [true, true, false])
        #expect(groups[1].points.last?.id == now && groups[2].points.first?.id == now)
        #expect(groups[1].points.last?.value == 4.5 && groups[2].points.first?.value == 4.5)
        let selected = try #require(ForecastDetailScrubValue.resolve(at: now, samples: samples, interpolates: true))
        #expect(selected.point.value == 4.5 && selected.interval != nil)
        #expect(selected.point.id == now)
        #expect(ForecastDetailScrubValue.resolve(at: observedAt, samples: samples, interpolates: true)?.interval == nil)
        #expect(ForecastDetailScrubValue.resolve(at: now, samples: samples, interpolates: false)?.point.id == observedAt)
        #expect(ForecastDetailScrubValue.resolve(at: day.addingTimeInterval(19 * 3600), samples: samples, interpolates: true) == nil)
        #expect(samples.first(where: { $0.id == observedAt })?.reading.isObserved == true)
        #expect(detail.samples(for: .probability, preferences: preferences).count == forecasts.count)
        #expect(detail.samples(for: .apparent, preferences: preferences).first?.value == 3)
        #expect(detail.samples(for: .precipitation, preferences: preferences).count == 1)
        #expect(ForecastDetailSample.nearest(to: day.addingTimeInterval(19 * 3600), in: samples) == nil)
        #expect(ForecastDetailSample.nearest(to: now, in: samples)?.id == observedAt)
        #expect(ForecastDetailSeries.gaps(in: day..<end, samples: samples).contains { $0.contains(day.addingTimeInterval(19 * 3600)) })
        #expect(KMACalendar.isoDateStringKST(for: detail.end) == "2027-01-01")
    }

    @Test("일별 그래프는 23시를 끝으로 쓰고 유효한 자정 전 관측과 현재 시각을 포함한다")
    func forecastDetailChartTimeDomain() throws {
        let start = try #require(KMACalendar.parseKST(dateString: "20261231", timeString: "0000"))
        let finalHour = start.addingTimeInterval(23 * 3600)
        let midnight = start.addingTimeInterval(24 * 3600)
        let late = midnight.addingTimeInterval(-60)
        let forecasts = (0...24).map { hour in
            let time = KMACalendar.addingHoursKST(hour, to: start)
            return HourlyForecast(validAt: time, temperatureCelsius: Double(hour), apparentTemperature: .unavailable,
                condition: WeatherCondition(sky: .clear), precipitationProbabilityPercent: 10,
                hourlyPrecipitation: .none, hourlySnowfall: .unavailable, humidityPercent: nil, wind: WindVector(),
                primaryProvenance: DataProvenance(product: .shortTermForecast, issuedAt: start, validAt: time, fetchedAt: start))
        }
        func observation(at date: Date) -> CurrentConditions {
            CurrentConditions(observedAt: date, temperatureCelsius: 2, apparentTemperature: .unavailable,
                humidityPercent: nil, precipitationType: nil, hourlyPrecipitation: .none, wind: WindVector(),
                condition: WeatherCondition(sky: .clear),
                provenance: DataProvenance(product: .ultraShortNowcast, issuedAt: date, validAt: date, fetchedAt: date))
        }
        let day = ForecastDetailDay(start: start, daily: nil, hourly: forecasts, observation: observation(at: start))
        let samples = day.samples(for: .temperature, preferences: .default)
        #expect(samples.count == 24)
        #expect(day.chartTimeDomain(samples: samples, now: start) == start...finalHour)
        #expect(ForecastDetailSample.nearest(to: start, in: samples)?.reading.isObserved == true)
        #expect(ForecastDetailSample.nearest(to: finalHour, in: samples)?.id == finalHour)
        #expect(ForecastDetailSeries.gaps(in: start..<midnight, samples: samples).isEmpty)

        let missing = Array(samples.dropLast())
        #expect(day.chartTimeDomain(samples: missing, now: midnight) == start...finalHour)
        #expect(ForecastDetailSeries.gaps(in: start..<midnight, samples: missing).contains {
            $0.contains(finalHour.addingTimeInterval(-60))
        })
        #expect(ForecastDetailSample.nearest(to: finalHour, in: missing) == nil)
        #expect(day.chartTimeDomain(samples: samples, now: late) == start...late)
        let lateDay = ForecastDetailDay(start: start, daily: nil, hourly: forecasts, observation: observation(at: late))
        #expect(lateDay.chartTimeDomain(samples: lateDay.samples(for: .temperature, preferences: .default), now: midnight) == start...late)

        let nextDay = ForecastDetailDay(start: midnight, daily: nil, hourly: forecasts, observation: observation(at: late))
        #expect(nextDay.chartTimeDomain(samples: nextDay.samples(for: .temperature, preferences: .default), now: late)
            == midnight...KMACalendar.addingHoursKST(23, to: midnight))
    }

    @Test("상세 지표는 보완 필드의 출처와 체감온도 산출의 입력 출처를 유지한다")
    func forecastDetailsAttributeSupplementedFields() {
        let date = Date(timeIntervalSince1970: 100_000)
        let ultra = DataProvenance(product: .ultraShortForecast, issuedAt: date, fetchedAt: date)
        let short = DataProvenance(product: .shortTermForecast, issuedAt: date, fetchedAt: date)
        let slot = HourlyForecast(
            validAt: date, temperatureCelsius: 29,
            apparentTemperature: .calculated(celsius: 31, formula: .kmaSummerWetBulbStull),
            condition: WeatherCondition(sky: .overcast, lightning: LightningStatus.none),
            precipitationProbabilityPercent: 20, hourlyPrecipitation: .unavailable,
            hourlySnowfall: .unavailable, humidityPercent: 79,
            wind: WindVector(directionDegrees: 180), primaryProvenance: ultra,
            supplementedFields: [
                .init(field: .precipitationProbability, provenance: short),
                .init(field: .humidity, provenance: short)
            ]
        )
        let reading = ForecastDetailReading.forecast(slot)
        let day = ForecastDetailDay(start: KMACalendar.startOfDayKST(for: date), daily: nil,
                                    hourly: [slot], observation: nil)
        #expect(reading.provenance(for: .probability).product == .shortTermForecast)
        #expect(reading.sources(for: .apparent).map(\.product) == [.ultraShortForecast, .shortTermForecast])
        #expect(day.availability(for: .wind, preferences: .default) == .reported)
        #expect(day.samples(for: .wind, preferences: .default).isEmpty)
        #expect(day.availability(for: .precipitation, preferences: .default) == .unavailable)
        #expect(LightningStatus.none.forecastText != nil)
        #expect(LightningStatus.unknown(rawValue: "-").forecastText == nil)
        #expect(ForecastDetailTopic.probability.primaryMetric == .probability)
        #expect(!ForecastDetailTopic.warnings.hasDates)
    }

    @Test("정읍시 2026-12-02 시나리오: 산출식·실제 기온 대체 전환 시 끊김 없는 체감온도 그래프, 실제 온도 전환, 중기 미지원 및 구버전 캐시 복원 검증")
    func jeongeupDec2ContinuousApparentChartMidTermAndLegacyCache() throws {
        let jeongeupGrid = try KMAGridConverter.grid(latitude: 35.5699, longitude: 126.8560)
        let now = try #require(KMACalendar.makeDateKST(year: 2026, month: 12, day: 1, hour: 22, minute: 0))
        let dec2Start = try #require(KMACalendar.makeDateKST(year: 2026, month: 12, day: 2, hour: 0, minute: 0))
        let dec3Start = KMACalendar.addingDaysKST(1, to: dec2Start)
        let prov = DataProvenance(product: .shortTermForecast, issuedAt: now, validAt: dec2Start, fetchedAt: now)

        // 2026-12-02 00:00~23:00 (24개 정시) + 다음 날 00:00 (제외 대상):
        // 새벽 약풍(0.0~0.9m/s) -> 오전 강풍·저온(2.8m/s, 3°C) -> 낮 기온 11.5°C(>10°C) -> 저녁 강풍·영하(-1°C, 3.2m/s)
        let profile: [(temp: Double, wind: Double)] = (0...24).map { hour in
            switch hour {
            case 0...5: return (2.0 - Double(hour) * 0.3, hour == 2 ? 0.0 : 0.8)      // 풍속 < 1.3m/s (0m/s 포함) -> 대체값
            case 6...10: return (3.0 + Double(hour - 6), 2.8)                          // Ta <= 10°C, V >= 1.3m/s -> 공식 산출값
            case 11...15: return (11.5, 2.4)                                           // Ta > 10°C -> 대체값
            default: return (5.0 - Double(hour - 16) * 0.8, 3.2)                       // 저녁 냉각 + 바람 -> 공식 산출값
            }
        }

        let hourlyWithNextMidnight: [HourlyForecast] = profile.enumerated().map { hour, item in
            let validAt = KMACalendar.addingHoursKST(hour, to: dec2Start)
            let wind = WindVector(directionDegrees: 315, speed: .metersPerSecond(item.wind))
            let apparent = ApparentTemperatureCalculator.calculate(
                temperatureCelsius: item.temp,
                humidityPercent: 60,
                windSpeed: wind.speed,
                at: validAt
            )
            return HourlyForecast(
                validAt: validAt,
                temperatureCelsius: item.temp,
                apparentTemperature: apparent,
                condition: WeatherCondition(sky: .partlyCloudy, precipitation: PrecipitationType.none),
                precipitationProbabilityPercent: 10,
                hourlyPrecipitation: .none,
                hourlySnowfall: .none,
                humidityPercent: 60,
                wind: wind,
                primaryProvenance: prov
            )
        }

        let dec2Detail = ForecastDetailDay(
            start: dec2Start,
            daily: nil,
            hourly: hourlyWithNextMidnight,
            observation: nil,
            today: KMACalendar.startOfDayKST(for: now)
        )

        // 다음 날 00:00 이후 슬롯 제외 및 24시간 연속 샘플 생성 확인
        #expect(dec2Detail.hourly.count == 24)
        #expect(dec2Detail.hourly.allSatisfy { $0.validAt < dec3Start })

        let tempSamples = dec2Detail.samples(for: .temperature, preferences: .default)
        let apparentSamples = dec2Detail.samples(for: .apparent, preferences: .default)
        #expect(tempSamples.count == 24)
        #expect(apparentSamples.count == 24)

        // 산출식 구간과 대체 구간이 번갈아 나와도 단일 연속 시리즈를 이루며 '수치 없음' 공백(gap)이 없어야 한다.
        let series = ForecastDetailSeries.make(from: apparentSamples, now: now)
        let gaps = ForecastDetailSeries.gaps(in: dec2Start..<dec3Start, samples: apparentSamples)
        #expect(series.count == 1)
        #expect(series.first?.points.count == 24)
        #expect(gaps.isEmpty)

        // 출처 구분 및 실제 온도 vs 체감온도 값 비교 검증
        let calmSample = try #require(apparentSamples.first { KMACalendar.hourKST(for: $0.id) == 2 })
        let windySample = try #require(apparentSamples.first { KMACalendar.hourKST(for: $0.id) == 7 })
        let mildSample = try #require(apparentSamples.first { KMACalendar.hourKST(for: $0.id) == 13 })
        let windyTempSample = try #require(tempSamples.first { KMACalendar.hourKST(for: $0.id) == 7 })

        #expect(calmSample.reading.apparent.isAirTemperatureFallback == true)
        #expect(calmSample.reading.sourceLabel(for: .apparent) == "예보 기온 대체 추정")
        #expect(windySample.reading.apparent.isCalculatedEstimate == true)
        #expect(windySample.reading.sourceLabel(for: .apparent) == "예보 기반 계산")
        #expect(windySample.value < windyTempSample.value)
        #expect(mildSample.reading.apparent == .airTemperatureFallback(celsius: 11.5))

        // 실제로 풍속 입력이 누락된 시각만 공백으로 남고 임의 보간하지 않는지 확인
        var hourlyWithOneMissingWind = Array(hourlyWithNextMidnight.prefix(24))
        let missingSlotDate = KMACalendar.addingHoursKST(10, to: dec2Start)
        hourlyWithOneMissingWind[10] = HourlyForecast(
            validAt: missingSlotDate,
            temperatureCelsius: 6.0,
            apparentTemperature: ApparentTemperatureCalculator.calculate(
                temperatureCelsius: 6.0, humidityPercent: 60, windSpeed: .unavailable, at: missingSlotDate
            ),
            condition: WeatherCondition(sky: .clear),
            precipitationProbabilityPercent: 0,
            hourlyPrecipitation: .none,
            hourlySnowfall: .none,
            humidityPercent: 60,
            wind: WindVector(speed: .unavailable),
            primaryProvenance: prov
        )
        let partialDay = ForecastDetailDay(start: dec2Start, daily: nil, hourly: hourlyWithOneMissingWind, observation: nil)
        let partialSamples = partialDay.samples(for: .apparent, preferences: .default)
        #expect(partialSamples.count == 23)
        #expect(ForecastDetailSeries.gaps(in: dec2Start..<dec3Start, samples: partialSamples).count == 1)

        // 중기예보 구간(시간별 예보 없음, 일별 최고·최저만 존재): 실제 온도는 .daily, 체감온도는 .unavailable 및 빈 샘플
        let midDayStart = KMACalendar.addingDaysKST(5, to: dec2Start)
        let midDaily = DailyForecast(
            dateKST: KMACalendar.isoDateStringKST(for: midDayStart),
            startOfDayKST: midDayStart,
            resolution: .regionalMidTerm(landRegId: "11F10000", temperatureRegId: "11F10203"),
            minTemperature: TemperatureExtrema(valueCelsius: -2, source: .midTermRegional(temperatureRegId: "11F10203"), provenance: prov),
            maxTemperature: TemperatureExtrema(valueCelsius: 7, source: .midTermRegional(temperatureRegId: "11F10203"), provenance: prov),
            morning: nil,
            afternoon: nil,
            allDayCondition: WeatherCondition(sky: .clear),
            maxPrecipitationProbabilityPercent: 10,
            provenances: [prov]
        )
        let midDetailDay = ForecastDetailDay(start: midDayStart, daily: midDaily, hourly: [], observation: nil, today: KMACalendar.startOfDayKST(for: now))
        #expect(midDetailDay.availability(for: .temperature, preferences: .default) == .daily)
        #expect(midDetailDay.availability(for: .apparent, preferences: .default) == .unavailable)
        #expect(midDetailDay.samples(for: .apparent, preferences: .default).isEmpty)

        // 구버전 캐시 JSON("outsideFormulaDomain") 디코딩 시 저장된 기온·풍속으로 자동 복원되는지 검증
        let sampleSnap = WeatherSnapshot(
            grid: jeongeupGrid,
            midTermRegion: nil,
            generatedAt: now,
            current: nil,
            hourly: [hourlyWithNextMidnight[0]],
            daily: [],
            midTermOutlook: nil,
            sectionStatuses: WeatherSectionStatuses(
                current: .unavailable(reason: .noData),
                hourly: .available,
                daily: .unavailable(reason: .noData),
                midTermOutlook: .unavailable(reason: .notRequested)
            )
        )
        let encoded = try KMAJSONCoding.makeEncoder().encode(sampleSnap)
        let legacyJSON = try #require(String(data: encoded, encoding: .utf8))
            .replacingOccurrences(
                of: "\"airTemperatureFallback\":{\"celsius\":2}",
                with: "\"outsideFormulaDomain\":{}"
            )
        let decodedLegacy = try KMAJSONCoding.makeDecoder().decode(WeatherSnapshot.self, from: Data(legacyJSON.utf8))
        #expect(decodedLegacy.hourly.first?.apparentTemperature == .airTemperatureFallback(celsius: 2.0))
    }

    @Test("날짜별 상세 체감온도 최저·최고 범위 요약: 24시간·부분 시각·실황 우선 병합·자정 경계·중기 빈 상태 및 실제 기온 분리 검증")
    func forecastDetailApparentTemperatureRangePerDateAndSpan() throws {
        let jeongeupGrid = try GridCoordinate.validated(nx: 56, ny: 80)
        let now = try #require(KMACalendar.makeDateKST(year: 2026, month: 12, day: 2, hour: 9, minute: 15))
        let dec2Start = try #require(KMACalendar.makeDateKST(year: 2026, month: 12, day: 2, hour: 0, minute: 0))
        let dec3Start = KMACalendar.addingDaysKST(1, to: dec2Start)
        let dec4Start = KMACalendar.addingDaysKST(2, to: dec2Start)
        let midDayStart = KMACalendar.addingDaysKST(5, to: dec2Start)

        let prov = DataProvenance(
            product: .shortTermForecast,
            issuedAt: try #require(KMACalendar.makeDateKST(year: 2026, month: 12, day: 1, hour: 23, minute: 0)),
            validAt: dec2Start,
            fetchedAt: now
        )
        let obsProv = DataProvenance(
            product: .ultraShortNowcast,
            issuedAt: try #require(KMACalendar.makeDateKST(year: 2026, month: 12, day: 2, hour: 9, minute: 0)),
            validAt: KMACalendar.addingHoursKST(9, to: dec3Start),
            fetchedAt: now
        )

        // 12월 2일: 24개 시각 전체 유효(산출식 + 대체 추정 혼합) + 다음 날 00:00 극단값(-25°C, 8m/s) 포함
        let dec2AndMidnightSlots: [HourlyForecast] = (0...24).map { hourOffset in
            let validAt = KMACalendar.addingHoursKST(hourOffset, to: dec2Start)
            let temp: Double
            let windMps: Double
            if hourOffset == 24 {
                // 다음 날 00:00 슬롯 — 12월 2일 범위에서 반드시 제외되어야 한다.
                temp = -25.0
                windMps = 8.0
            } else if hourOffset < 6 {
                // 산출식 적용 구간: 기온 0°C, 풍속 4.0m/s -> 체감온도 약 -4.2°C
                temp = 0.0
                windMps = 4.0
            } else if hourOffset < 12 {
                // 풍속 0.8m/s (< 1.3m/s) -> 기온 대체 추정 구간 (3.0°C)
                temp = 3.0
                windMps = 0.8
            } else {
                // 기온 12.0°C (> 10.0°C) -> 기온 대체 추정 구간 (12.0°C)
                temp = 12.0
                windMps = 2.5
            }
            let apparent = ApparentTemperatureCalculator.calculate(
                temperatureCelsius: temp,
                humidityPercent: 55,
                windSpeed: .metersPerSecond(windMps),
                at: validAt
            )
            return HourlyForecast(
                validAt: validAt,
                temperatureCelsius: temp,
                apparentTemperature: apparent,
                condition: WeatherCondition(sky: .clear),
                precipitationProbabilityPercent: 0,
                hourlyPrecipitation: .none,
                hourlySnowfall: .none,
                humidityPercent: 55,
                wind: WindVector(speed: .metersPerSecond(windMps)),
                primaryProvenance: prov
            )
        }

        // 일별 실제 기온 최저(-10°C)·최고(22°C)를 의도적으로 체감온도와 다르게 설정하여 복사되지 않음을 검증
        let dec2Daily = DailyForecast(
            dateKST: "2026-12-02",
            startOfDayKST: dec2Start,
            resolution: .grid5km(jeongeupGrid),
            minTemperature: TemperatureExtrema(valueCelsius: -10.0, source: .shortTermDailyExtrema, provenance: prov),
            maxTemperature: TemperatureExtrema(valueCelsius: 22.0, source: .shortTermDailyExtrema, provenance: prov),
            morning: nil,
            afternoon: nil,
            allDayCondition: WeatherCondition(sky: .clear),
            maxPrecipitationProbabilityPercent: 0,
            provenances: [prov]
        )

        let dec2Day = ForecastDetailDay(
            start: dec2Start,
            daily: dec2Daily,
            hourly: dec2AndMidnightSlots,
            observation: nil,
            today: dec2Start
        )
        let dec2Range = try #require(dec2Day.apparentTemperatureRange)
        let expectedWindChillAtZeroAndFourMps = try #require(
            ApparentTemperatureCalculator.calculate(
                temperatureCelsius: 0.0,
                humidityPercent: 55,
                windSpeed: .metersPerSecond(4.0),
                at: dec2Start
            ).celsiusValue
        )

        #expect(dec2Range.validSlotCount == 24)
        #expect(dec2Range.hasFullDayCoverage == true)
        #expect(dec2Range.sectionTitle == "일별 체감온도 범위")
        #expect(dec2Range.containsFormulaValue == true)
        #expect(dec2Range.containsAirTemperatureFallback == true)
        #expect(dec2Range.minCelsius == expectedWindChillAtZeroAndFourMps)
        #expect(dec2Range.maxCelsius == 12.0)
        // 실제 기온 최저(-10)·최고(22) 및 다음 날 00:00 슬롯이 섞이지 않았는지 확인
        #expect(dec2Range.minCelsius > -10.0)
        #expect(dec2Range.maxCelsius < 22.0)
        // 실제 온도 시간별 선 그래프 샘플은 그대로 24개 유지된다
        #expect(dec2Day.samples(for: .temperature, preferences: .default).count == 24)

        // 부분 시각 제공 + 동일 시각 실황 우선 병합 + 산출식 전용 문구 검증 (12월 3일: 3시간 간격 4개 슬롯만 제공)
        let dec3PartialSlots: [HourlyForecast] = [3, 6, 9, 12].map { hourOffset in
            let validAt = KMACalendar.addingHoursKST(hourOffset, to: dec3Start)
            let temp = Double(hourOffset - 6) // -3°C, 0°C, 3°C, 6°C (모두 <= 10°C, 풍속 3.0m/s -> 산출식)
            return HourlyForecast(
                validAt: validAt,
                temperatureCelsius: temp,
                apparentTemperature: ApparentTemperatureCalculator.calculate(
                    temperatureCelsius: temp,
                    humidityPercent: 50,
                    windSpeed: .metersPerSecond(3.0),
                    at: validAt
                ),
                condition: WeatherCondition(sky: .partlyCloudy),
                precipitationProbabilityPercent: 10,
                hourlyPrecipitation: .none,
                hourlySnowfall: .none,
                humidityPercent: 50,
                wind: WindVector(speed: .metersPerSecond(3.0)),
                primaryProvenance: prov
            )
        }
        let obsAtNine = CurrentConditions(
            observedAt: KMACalendar.addingHoursKST(9, to: dec3Start),
            temperatureCelsius: -8.0,
            apparentTemperature: ApparentTemperatureCalculator.calculate(
                temperatureCelsius: -8.0,
                humidityPercent: 50,
                windSpeed: .metersPerSecond(5.0),
                at: KMACalendar.addingHoursKST(9, to: dec3Start)
            ),
            humidityPercent: 50,
            precipitationType: PrecipitationType.none,
            hourlyPrecipitation: .none,
            wind: WindVector(speed: .metersPerSecond(5.0)),
            condition: WeatherCondition(sky: .clear),
            provenance: obsProv
        )
        let dec3PartialDay = ForecastDetailDay(
            start: dec3Start,
            daily: nil,
            hourly: dec3PartialSlots,
            observation: obsAtNine,
            today: dec3Start
        )
        let dec3Range = try #require(dec3PartialDay.apparentTemperatureRange)
        #expect(dec3Range.validSlotCount == 4)
        #expect(dec3Range.hasFullDayCoverage == false)
        #expect(dec3Range.sectionTitle == "제공 시각 기준 체감온도 범위")
        #expect(dec3Range.containsFormulaValue == true)
        #expect(dec3Range.containsAirTemperatureFallback == false)
        #expect(dec3Range.footnote.contains("제공된 4개 시각"))
        #expect(dec3Range.minCelsius == obsAtNine.apparentTemperature.celsiusValue)

        // 대체 추정 전용 부분 시각 날짜(12월 4일: 단일 슬롯 14.0°C) 및 다중 날짜 ForecastDetailData 스케일·전환 검증
        let dec4SingleSlot = HourlyForecast(
            validAt: KMACalendar.addingHoursKST(15, to: dec4Start),
            temperatureCelsius: 14.0,
            apparentTemperature: .airTemperatureFallback(celsius: 14.0),
            condition: WeatherCondition(sky: .clear),
            precipitationProbabilityPercent: 0,
            hourlyPrecipitation: .none,
            hourlySnowfall: .none,
            humidityPercent: 45,
            wind: WindVector(speed: .metersPerSecond(1.0)),
            primaryProvenance: prov
        )
        let midDaily = DailyForecast(
            dateKST: KMACalendar.isoDateStringKST(for: midDayStart),
            startOfDayKST: midDayStart,
            resolution: .regionalMidTerm(landRegId: "11F10000", temperatureRegId: "11F10203"),
            minTemperature: TemperatureExtrema(valueCelsius: -2, source: .midTermRegional(temperatureRegId: "11F10203"), provenance: prov),
            maxTemperature: TemperatureExtrema(valueCelsius: 7, source: .midTermRegional(temperatureRegId: "11F10203"), provenance: prov),
            morning: nil,
            afternoon: nil,
            allDayCondition: WeatherCondition(sky: .clear),
            maxPrecipitationProbabilityPercent: 10,
            provenances: [prov]
        )

        let multiDaySnapshot = WeatherSnapshot(
            grid: jeongeupGrid,
            midTermRegion: nil,
            generatedAt: now,
            current: nil,
            hourly: Array(dec2AndMidnightSlots.prefix(24)) + dec3PartialSlots + [dec4SingleSlot],
            daily: [dec2Daily, midDaily],
            midTermOutlook: nil,
            sectionStatuses: WeatherSectionStatuses(
                current: .unavailable(reason: .noData),
                hourly: .available,
                daily: .available,
                midTermOutlook: .unavailable(reason: .notRequested)
            )
        )
        let loadResult = WeatherLoadResult(
            snapshot: multiDaySnapshot,
            freshness: WeatherFreshnessPolicy.evaluate(snapshot: multiDaySnapshot, at: now, lastRefreshSucceeded: true),
            source: .network,
            nextSuggestedRefreshAt: now.addingTimeInterval(600)
        )
        let detailData = ForecastDetailData(result: loadResult)

        // 날짜 변경 시 해당 날짜의 체감온도 범위가 갱신되고, 중기 구간에서는 nil(빈 상태)을 반환한다
        #expect(detailData.day(at: dec2Start).apparentTemperatureRange?.maxCelsius == 12.0)
        #expect(detailData.day(at: dec4Start).apparentTemperatureRange?.minCelsius == 14.0)
        #expect(detailData.day(at: dec4Start).apparentTemperatureRange?.containsFormulaValue == false)
        #expect(detailData.day(at: dec4Start).apparentTemperatureRange?.containsAirTemperatureFallback == true)
        #expect(detailData.day(at: midDayStart).apparentTemperatureRange == nil)
        #expect(
            ForecastDetailMetric.apparent.emptyStateMessage(on: detailData.day(at: midDayStart))
                == "중기예보 구간에는 시간별 기온·풍속·습도가 제공되지 않아 체감온도를 표시하지 않습니다."
        )
        let emptyDay = ForecastDetailDay(start: KMACalendar.addingDaysKST(-1, to: dec2Start), daily: nil, hourly: [], observation: nil)
        #expect(emptyDay.apparentTemperatureRange == nil)
        #expect(ForecastDetailMetric.apparent.emptyStateMessage(on: emptyDay) == "이 날짜의 체감온도 자료가 없습니다.")

        let span = try #require(detailData.apparentTemperatureSpan(history: nil))
        let dec3ForecastOnlyMin = try #require(dec3PartialSlots.first?.apparentTemperature.celsiusValue)
        #expect(span.min == min(expectedWindChillAtZeroAndFourMps, dec3ForecastOnlyMin))
        #expect(span.max == 14.0)
    }
}

extension WeatherNormalizationAndMergeTests {
    @Test("날짜 양 끝에서 왕복하면 같은 세 페이지를 유지하고 직접 선택한 날짜는 바로 옆에 둔다")
    func forecastPageWindow() {
        let day = KMACalendar.startOfDayKST(for: Date())
        let dates = [0, 1, 2, 4, 5].map { KMACalendar.addingDaysKST($0, to: day) }
        let windows = dates.map { ForecastDaySwipe.pages(around: $0, dates: dates) }
        #expect(windows[0] == Array(dates.prefix(3)))
        #expect(windows[0] == windows[1])
        #expect(windows[2] == Array(dates[1...3]))
        #expect(windows[3] == windows[4])
        #expect(windows[4] == Array(dates.suffix(3)))
        #expect(ForecastDaySwipe.pages(around: day, dates: dates, jump: dates[2]) == [day, dates[2], dates[1]])
        #expect(ForecastDaySwipe.pages(around: dates[4], dates: dates, jump: day) == [dates[3], day, dates[4]])
        #expect(ForecastDaySwipe.pages(around: day, dates: []) == [day])
        #expect(ForecastDaySwipe.pages(around: day, dates: Array(dates.prefix(2))) == Array(dates.prefix(2)))
    }

    @Test("날짜 스와이프는 선택 가능한 인접 날짜로만 이동하고 대각선·짧은 이동·반전을 취소한다")
    func detailDaySwipe() {
        let today = KMACalendar.startOfDayKST(for: Date())
        let dates = [-1, 0, 2].map { KMACalendar.addingDaysKST($0, to: today) }
        let left = CGSize(width: -125, height: 18)
        let right = CGSize(width: 125, height: 18)
        #expect(ForecastDaySwipe.target(from: today, dates: dates, translation: left) == dates[2])
        #expect(ForecastDaySwipe.target(from: today, dates: dates, translation: right) == dates[0])
        #expect(ForecastDaySwipe.target(from: dates[2], dates: dates, translation: left) == nil)
        #expect(ForecastDaySwipe.target(from: dates[0], dates: dates, translation: right) == nil)
        #expect(ForecastDaySwipe.target(from: today, dates: dates, translation: CGSize(width: 80, height: 70)) == nil)
        #expect(!ForecastDaySwipe.shouldCommit(distance: 24, predicted: 250, width: 400))
        #expect(!ForecastDaySwipe.shouldCommit(distance: 120, predicted: -30, width: 400))
        #expect(ForecastDaySwipe.shouldCommit(distance: -120, predicted: -125, width: 400))
        #expect(ForecastDaySwipe.shouldCommit(distance: 52, predicted: 240, width: 400))
    }
}

extension WeatherNormalizationAndMergeTests {
    @Test("날짜 페이지는 손가락을 따라가며 양 끝에서 저항하고 남은 거리와 속도에 맞춰 정착한다")
    func detailDayMotion() {
        #expect(ForecastDaySwipe.offset(-115, width: 400, hasNeighbor: true) == -115)
        #expect(ForecastDaySwipe.offset(50, width: 400, hasNeighbor: true) == 50)
        #expect(ForecastDaySwipe.offset(500, width: 400, hasNeighbor: true) == 400)
        let edge = ForecastDaySwipe.offset(100, width: 400, hasNeighbor: false)
        #expect(edge > 0 && edge < 32)
        #expect(ForecastDaySwipe.offset(-100, width: 400, hasNeighbor: false) == -edge)
        #expect(ForecastDaySwipe.offset(200, width: 400, hasNeighbor: false) < 2 * edge)
        let slow = ForecastDaySwipe.settling(remaining: -250, velocity: 0, width: 400)
        let fast = ForecastDaySwipe.settling(remaining: -250, velocity: -1450, width: 400)
        #expect(fast.seconds < slow.seconds && fast.controlY > slow.controlY)
        #expect(ForecastDaySwipe.settling(remaining: 10, velocity: 9000, width: 400).controlY == 1)
        #expect(ForecastDaySwipe.settling(remaining: 100, velocity: -200, width: 400).controlY == 0)
        #expect(ForecastDaySwipe.settling(remaining: 50, velocity: 0, width: 400).seconds < slow.seconds)
    }
}

extension WeatherNormalizationAndMergeTests {
    private static func currentMemoryFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size) / 4
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / (1024.0 * 1024.0)
    }

    private static func makeFull10DayForecastDetailData() throws -> (ForecastDetailData, Date) {
        let grid = try GridCoordinate.validated(nx: 60, ny: 127)
        let now = try #require(KMACalendar.makeDateKST(year: 2026, month: 12, day: 13, hour: 14, minute: 20))
        let today = KMACalendar.startOfDayKST(for: now)
        let shortProv = DataProvenance(product: .shortTermForecast, issuedAt: KMACalendar.addingHoursKST(11, to: today), validAt: today, fetchedAt: now)
        let midProv = DataProvenance(product: .midTermLandForecast, issuedAt: KMACalendar.addingHoursKST(6, to: today), validAt: today, fetchedAt: now)
        let obsProv = DataProvenance(product: .ultraShortNowcast, issuedAt: KMACalendar.addingHoursKST(14, to: today), validAt: KMACalendar.addingHoursKST(14, to: today), fetchedAt: now)

        // 4 days of dense hourly data (오늘~3일후: 96 slots with temp, pop, rain, wind, humidity, snow)
        var hourly: [HourlyForecast] = []
        for dayOffset in 0..<4 {
            let dayStart = KMACalendar.addingDaysKST(dayOffset, to: today)
            for hour in 0..<24 {
                let validAt = KMACalendar.addingHoursKST(hour, to: dayStart)
                let temp = Double(dayOffset) * 1.5 + sin(Double(hour - 6) / 24.0 * .pi * 2) * 5.0 + 3.0
                let windMps = 1.0 + Double((hour + dayOffset) % 5) * 0.9
                let apparent = ApparentTemperatureCalculator.calculate(
                    temperatureCelsius: temp, humidityPercent: 55 + (hour % 25),
                    windSpeed: .metersPerSecond(windMps), at: validAt
                )
                hourly.append(HourlyForecast(
                    validAt: validAt,
                    temperatureCelsius: temp,
                    apparentTemperature: apparent,
                    condition: WeatherCondition(sky: hour % 3 == 0 ? .clear : .partlyCloudy, precipitation: hour == 15 ? .rain : .none),
                    precipitationProbabilityPercent: (hour * 10) % 90,
                    hourlyPrecipitation: hour == 15 ? .millimeters(1.5) : .none,
                    hourlySnowfall: .none,
                    humidityPercent: 50 + (hour % 30),
                    wind: WindVector(directionDegrees: Double((hour * 15) % 360), speed: .metersPerSecond(windMps)),
                    primaryProvenance: shortProv
                ))
            }
        }

        // 10 daily entries (4 short-term + 6 mid-term)
        let daily: [DailyForecast] = (0..<10).map { offset in
            let dayStart = KMACalendar.addingDaysKST(offset, to: today)
            let isMid = offset >= 4
            let prov = isMid ? midProv : shortProv
            return DailyForecast(
                dateKST: KMACalendar.isoDateStringKST(for: dayStart),
                startOfDayKST: dayStart,
                resolution: isMid ? .regionalMidTerm(landRegId: "11B00000", temperatureRegId: "11B10101") : .grid5km(grid),
                minTemperature: TemperatureExtrema(valueCelsius: -2.0 + Double(offset % 4), source: isMid ? .midTermRegional(temperatureRegId: "11B10101") : .shortTermDailyExtrema, provenance: prov),
                maxTemperature: TemperatureExtrema(valueCelsius: 8.0 + Double(offset % 5), source: isMid ? .midTermRegional(temperatureRegId: "11B10101") : .shortTermDailyExtrema, provenance: prov),
                morning: HalfDayForecast(condition: WeatherCondition(sky: .clear), precipitationProbabilityPercent: 10),
                afternoon: HalfDayForecast(condition: WeatherCondition(sky: .partlyCloudy), precipitationProbabilityPercent: 30),
                allDayCondition: WeatherCondition(sky: .partlyCloudy),
                maxPrecipitationProbabilityPercent: 30,
                provenances: [prov]
            )
        }

        let current = CurrentConditions(
            observedAt: KMACalendar.addingHoursKST(14, to: today),
            temperatureCelsius: 6.2,
            apparentTemperature: ApparentTemperatureCalculator.calculate(
                temperatureCelsius: 6.2, humidityPercent: 58, windSpeed: .metersPerSecond(2.8), at: KMACalendar.addingHoursKST(14, to: today)
            ),
            humidityPercent: 58,
            precipitationType: PrecipitationType.none,
            hourlyPrecipitation: .none,
            wind: WindVector(directionDegrees: 270, speed: .metersPerSecond(2.8)),
            condition: WeatherCondition(sky: .partlyCloudy),
            provenance: obsProv
        )

        let snapshot = WeatherSnapshot(
            grid: grid,
            midTermRegion: MidTermRegionCatalog.regionCode(for: "kr.seoul"),
            generatedAt: now,
            current: current,
            hourly: hourly,
            daily: daily,
            midTermOutlook: nil,
            sectionStatuses: WeatherSectionStatuses(
                current: .available, hourly: .available, daily: .available, midTermOutlook: .unavailable(reason: .noData)
            )
        )
        let result = WeatherLoadResult(
            snapshot: snapshot,
            freshness: WeatherFreshnessPolicy.evaluate(snapshot: snapshot, at: now, lastRefreshSucceeded: true),
            source: .network,
            nextSuggestedRefreshAt: now.addingTimeInterval(1800)
        )
        return (ForecastDetailData(result: result, referenceDate: now), today)
    }

    @Test("상세 화면 캐시(ForecastDetailCache) 재사용·선택적 무효화·차트 모델 정합성 검증")
    @MainActor
    func forecastDetailCacheReuseAndSelectiveInvalidation() throws {
        let (data, today) = try Self.makeFull10DayForecastDetailData()
        let tomorrow = KMACalendar.addingDaysKST(1, to: today)
        let midDay = KMACalendar.addingDaysKST(5, to: today)

        let cache = ForecastDetailCache(data: data, preferences: .default)
        #expect(cache.availableDates.count == 10)
        #expect(cache.supportedTopics.contains(.conditions))
        #expect(cache.supportedTopics.contains(.temperature))
        #expect(cache.supportedTopics.contains(.wind))

        let todayModel = cache.pageModel(for: today, category: .conditions, temperatureMetric: .temperature)
        let todayModelAgain = cache.pageModel(for: today, category: .conditions, temperatureMetric: .temperature)
        let tomorrowModel = cache.pageModel(for: tomorrow, category: .conditions, temperatureMetric: .temperature)
        let midModel = cache.pageModel(for: midDay, category: .conditions, temperatureMetric: .temperature)

        #expect(todayModel.sections == todayModelAgain.sections)
        #expect(todayModel.provenanceSummary == todayModelAgain.provenanceSummary)
        let tempChart = try #require(todayModel.sections.first(where: { $0.effectiveMetric == .temperature })?.chartModel)
        #expect(tempChart.samples.count == 24)
        #expect(tempChart.xTicks.count == 5)
        #expect(!tempChart.drawableGroups.isEmpty)
        #expect(tempChart.conditions.count == 8)
        #expect(tempChart.isNowInDay == true)

        // 중기예보 날짜는 시간별 차트 모델 없이 일별 요약만 유지한다.
        let midTempSection = try #require(midModel.sections.first(where: { $0.effectiveMetric == .temperature }))
        #expect(midTempSection.chartModel == nil)
        #expect(midTempSection.samples.isEmpty)

        // 체감온도 모드에서는 공통 스팬과 날짜별 체감온도 범위가 계산되고 차트 모델은 생성하지 않는다.
        let todayApparent = cache.pageModel(for: today, category: .conditions, temperatureMetric: .apparent)
        let apparentSection = try #require(todayApparent.sections.first(where: { $0.effectiveMetric == .apparent }))
        #expect(apparentSection.chartModel == nil)
        #expect(apparentSection.apparentRange != nil)
        #expect(todayApparent.apparentSpan != nil)

        // 오늘 과거 자료 갱신 시 오늘 캐시만 무효화되고 내일 실제 온도 모델은 그대로 유지된다.
        let obsProv = DataProvenance(
            product: .ultraShortNowcast,
            issuedAt: KMACalendar.addingHoursKST(3, to: today),
            validAt: KMACalendar.addingHoursKST(3, to: today),
            fetchedAt: data.referenceDate
        )
        let earlyObs = CurrentConditions(
            observedAt: KMACalendar.addingHoursKST(3, to: today),
            temperatureCelsius: -4.5,
            apparentTemperature: ApparentTemperatureCalculator.calculate(
                temperatureCelsius: -4.5, humidityPercent: 60, windSpeed: .metersPerSecond(4.0),
                at: KMACalendar.addingHoursKST(3, to: today)
            ),
            humidityPercent: 60,
            precipitationType: PrecipitationType.none,
            hourlyPrecipitation: .none,
            wind: WindVector(directionDegrees: 300, speed: .metersPerSecond(4.0)),
            condition: WeatherCondition(sky: .clear),
            provenance: obsProv
        )
        let updatedHistory = WeatherDayHistory(
            day: today,
            observations: [earlyObs.observedAt: earlyObs],
            forecasts: []
        )
        cache.updateHistory(updatedHistory, revision: 1)

        let todayAfterHistory = cache.pageModel(for: today, category: .conditions, temperatureMetric: .temperature)
        let tomorrowAfterHistory = cache.pageModel(for: tomorrow, category: .conditions, temperatureMetric: .temperature)
        #expect(todayAfterHistory.historyRevision == 1)
        #expect(todayAfterHistory.sections != todayModel.sections)
        #expect(tomorrowAfterHistory.historyRevision == 0)
        #expect(tomorrowAfterHistory.sections == tomorrowModel.sections)

        // 온도 단위 변경 시 캐시가 무효화되어 화씨 단위로 갱신된다.
        let fahrenheitPrefs = WeatherPreferences(temperatureUnit: .fahrenheit, windSpeedUnit: .metersPerSecond)
        cache.updatePreferences(fahrenheitPrefs)
        let todayFahrenheit = cache.pageModel(for: today, category: .conditions, temperatureMetric: .temperature)
        let fChart = try #require(todayFahrenheit.sections.first(where: { $0.effectiveMetric == .temperature })?.chartModel)
        #expect(fChart.unit == "°F")
        #expect(fChart != tempChart)
    }
}
