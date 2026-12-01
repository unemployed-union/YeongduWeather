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

    @Test("기상청 여름철·겨울철 체감온도 공식 계산값과 공식 제공값, 정의 구간 밖 상태 구분 검증")
    func apparentTemperatureSeasonalFormulasAndDistinction() throws {
        // 여름철 (7월 KST): Ta = 33.0°C, RH = 70%
        let julyDate = try #require(KMACalendar.makeDateKST(year: 2026, month: 7, day: 20, hour: 14, minute: 0))
        let summerVal = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: 33.0,
            humidityPercent: 70,
            windSpeed: .metersPerSecond(2.0),
            at: julyDate
        )
        #expect(summerVal.isCalculatedEstimate == true)
        if case .calculated(let celsius, let formula) = summerVal {
            #expect(formula == .kmaSummerWetBulbStull)
            #expect(celsius > 33.0 && celsius < 37.0)
        } else {
            Issue.record("Expected summer calculated apparent temperature")
        }

        // 겨울철 (1월 KST): Ta = -5.0°C, V = 5.0 m/s (18 km/h) -> JAG/TI 공식 정밀값 -11.2°C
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

        // 겨울철 정의 구간 밖 (기온 > 10°C 또는 풍속 < 1.3 m/s): 임의 추정값을 생성하지 않는다
        let calmWinter = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: 4.0,
            humidityPercent: 50,
            windSpeed: .metersPerSecond(0.8),
            at: janDate
        )
        #expect(calmWinter == .outsideFormulaDomain)

        let mildNovember = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: 14.0,
            humidityPercent: 50,
            windSpeed: .metersPerSecond(4.0),
            at: KMACalendar.makeDateKST(year: 2026, month: 11, day: 10, hour: 14, minute: 0)!
        )
        #expect(mildNovember == .outsideFormulaDomain)

        // 공식 제공값과의 타입 구분
        let official = ApparentTemperatureValue.officialProvided(celsius: -8.0)
        #expect(official.isCalculatedEstimate == false)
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

    @Test("상세 차트는 시간 공백을 이어 그리지 않고 관측과 예보를 분리한다")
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
        #expect(groups.map { $0.samples.count } == [2, 1, 2])
        #expect(groups.map(\.isPastForecast) == [true, false, false])
        #expect(samples.first(where: { $0.id == observedAt })?.reading.isObserved == true)
        #expect(detail.samples(for: .probability, preferences: preferences).count == forecasts.count)
        #expect(detail.samples(for: .apparent, preferences: preferences).first?.value == 3)
        #expect(detail.samples(for: .precipitation, preferences: preferences).count == 1)
        #expect(ForecastDetailSample.nearest(to: day.addingTimeInterval(19 * 3600), in: samples) == nil)
        #expect(ForecastDetailSample.nearest(to: now, in: samples)?.id == observedAt)
        #expect(ForecastDetailSeries.gaps(in: day..<end, samples: samples).contains { $0.contains(day.addingTimeInterval(19 * 3600)) })
        #expect(KMACalendar.isoDateStringKST(for: detail.end) == "2027-01-01")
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
}
