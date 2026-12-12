import Foundation

/// 상품별 수집 결과 묶음
public struct KMACollectedPayloads: Sendable {
    public struct TimedPayload<Value: Sendable>: Sendable {
        public let slot: KMABaseSlot
        public let fetchedAt: Date
        public let isMockData: Bool
        public let value: Value

        public init(slot: KMABaseSlot, fetchedAt: Date, isMockData: Bool, value: Value) {
            self.slot = slot
            self.fetchedAt = fetchedAt
            self.isMockData = isMockData
            self.value = value
        }
    }

    public let grid: GridCoordinate
    public let midTermRegion: MidTermRegionCode?
    public let generatedAt: Date
    public let nowcast: Result<TimedPayload<[KMANowcastRawItem]>, KMAUpstreamError>
    public let ultraShortForecast: Result<TimedPayload<[KMAForecastRawItem]>, KMAUpstreamError>
    public let shortTermForecast: Result<TimedPayload<[KMAForecastRawItem]>, KMAUpstreamError>
    public let midLandForecast: Result<TimedPayload<KMAMidLandRawItem>, KMAUpstreamError>?
    public let midTemperatureForecast: Result<TimedPayload<KMAMidTemperatureRawItem>, KMAUpstreamError>?
    public let midOutlook: Result<TimedPayload<KMAMidOutlookRawItem>, KMAUpstreamError>?

    public init(
        grid: GridCoordinate,
        midTermRegion: MidTermRegionCode?,
        generatedAt: Date,
        nowcast: Result<TimedPayload<[KMANowcastRawItem]>, KMAUpstreamError>,
        ultraShortForecast: Result<TimedPayload<[KMAForecastRawItem]>, KMAUpstreamError>,
        shortTermForecast: Result<TimedPayload<[KMAForecastRawItem]>, KMAUpstreamError>,
        midLandForecast: Result<TimedPayload<KMAMidLandRawItem>, KMAUpstreamError>? = nil,
        midTemperatureForecast: Result<TimedPayload<KMAMidTemperatureRawItem>, KMAUpstreamError>? = nil,
        midOutlook: Result<TimedPayload<KMAMidOutlookRawItem>, KMAUpstreamError>? = nil
    ) {
        self.grid = grid
        self.midTermRegion = midTermRegion
        self.generatedAt = generatedAt
        self.nowcast = nowcast
        self.ultraShortForecast = ultraShortForecast
        self.shortTermForecast = shortTermForecast
        self.midLandForecast = midLandForecast
        self.midTemperatureForecast = midTemperatureForecast
        self.midOutlook = midOutlook
    }
}

/// 기상청 다중 상품 응답 병합·단위 정규화·출처 보존 엔진 (`ARCHITECTURE.md` 준수)
public enum KMAWeatherNormalizer {
    private struct RawSlotBucket {
        let validAt: Date
        let product: WeatherProduct
        let issuedAt: Date
        let fetchedAt: Date
        let isMockData: Bool
        var temperature: Double?
        var dailyMinTemp: Double?
        var dailyMaxTemp: Double?
        var sky: SkyCondition?
        var pty: PrecipitationType?
        var lightning: LightningStatus?
        var pop: Int?
        var precipitation: PrecipitationAmount = .unavailable
        var snowfall: SnowfallAmount = .unavailable
        var humidity: Int?
        var windSpeed: WindSpeedValue = .unavailable
        var windDirection: Double?
        var eastWestWind: Double?
        var northSouthWind: Double?
        var waveHeight: Double?

        var hasHourlyWeatherElement: Bool {
            temperature != nil
                || sky != nil
                || pty != nil
                || lightning != nil
                || pop != nil
                || precipitation.isAvailable
                || snowfall.isAvailable
                || humidity != nil
                || windSpeed.exactMetersPerSecond != nil
                || windDirection != nil
        }

        func makeProvenance() -> DataProvenance {
            DataProvenance(
                product: product,
                issuedAt: issuedAt,
                observedAt: nil,
                validAt: validAt,
                fetchedAt: fetchedAt,
                isMockData: isMockData
            )
        }
    }

    private struct ShortTermDailyExtremaBucket {
        var tmn: (Double, DataProvenance)?
        var tmx: (Double, DataProvenance)?
    }

    public static func normalize(
        _ collected: KMACollectedPayloads,
        cachedToday: DailyForecast? = nil,
        earlierShortTerm: KMACollectedPayloads.TimedPayload<[KMAForecastRawItem]>? = nil
    ) -> WeatherSnapshot {
        let ultraResult = parseForecastBuckets(from: collected.ultraShortForecast, product: .ultraShortForecast)
        let shortResult = parseForecastBuckets(from: collected.shortTermForecast, product: .shortTermForecast)
        let today = KMACalendar.isoDateStringKST(for: collected.generatedAt)
        var extremaByDate = shortResult.extremaByDateKST
        var todayExtrema = extremaByDate[today] ?? ShortTermDailyExtremaBucket()
        if let cachedToday, cachedToday.dateKST == today {
            todayExtrema.tmn = todayExtrema.tmn ?? officialExtremum(cachedToday.minTemperature, for: today)
            todayExtrema.tmx = todayExtrema.tmx ?? officialExtremum(cachedToday.maxTemperature, for: today)
        }
        if let earlierShortTerm {
            let earlier = parseForecastBuckets(from: .success(earlierShortTerm), product: .shortTermForecast)
                .extremaByDateKST[today]
            todayExtrema.tmn = todayExtrema.tmn ?? earlier?.tmn
            todayExtrema.tmx = todayExtrema.tmx ?? earlier?.tmx
        }
        if todayExtrema.tmn != nil || todayExtrema.tmx != nil {
            extremaByDate[today] = todayExtrema
        }

        // 1. 시간별 예보 병합 (초단기 유효 구간은 초단기 우선 + 동일 시각 단기로만 결측 보완, 이후 단기)
        let mergedHourly = mergeHourlyBuckets(
            ultraBuckets: ultraResult.buckets,
            shortBuckets: shortResult.buckets
        )

        // 2. 현재 날씨 구성 (초단기실황 우선 + 예보 하늘상태/낙뢰 보완, 출처 분리 보존)
        let (currentConditions, currentStatus) = buildCurrentConditions(
            nowcastResult: collected.nowcast,
            ultraBuckets: ultraResult.buckets,
            shortBuckets: shortResult.buckets,
            referenceDate: collected.generatedAt
        )

        let hourlyStatus = computeHourlyStatus(
            mergedHourly: mergedHourly,
            ultraOutcome: collected.ultraShortForecast,
            shortOutcome: collected.shortTermForecast
        )

        // 3. 일별 예보 병합 (단기 KST 날짜별 그룹 + 중기 육상·기온 KST 날짜별 병합)
        let (dailyForecasts, dailyStatus) = buildDailyForecasts(
            grid: collected.grid,
            midTermRegion: collected.midTermRegion,
            referenceDate: collected.generatedAt,
            current: currentConditions,
            ultraBuckets: ultraResult.buckets,
            shortBuckets: shortResult.buckets,
            shortExtremaByDate: extremaByDate,
            shortOutcome: collected.shortTermForecast,
            midLandOutcome: collected.midLandForecast,
            midTempOutcome: collected.midTemperatureForecast
        )

        // 4. 중기 전망문 구성
        let (midOutlook, outlookStatus) = buildMidOutlook(
            region: collected.midTermRegion,
            outcome: collected.midOutlook
        )

        return WeatherSnapshot(
            schemaVersion: WeatherSnapshot.currentSchemaVersion,
            grid: collected.grid,
            midTermRegion: collected.midTermRegion,
            generatedAt: collected.generatedAt,
            current: currentConditions,
            hourly: mergedHourly,
            daily: dailyForecasts,
            midTermOutlook: midOutlook,
            sectionStatuses: WeatherSectionStatuses(
                current: currentStatus,
                hourly: hourlyStatus,
                daily: dailyStatus,
                midTermOutlook: outlookStatus
            )
        )
    }

    static func needsEarlierDailyExtrema(
        _ payload: KMACollectedPayloads.TimedPayload<[KMAForecastRawItem]>,
        cachedToday: DailyForecast?,
        on date: Date
    ) -> Bool {
        let today = KMACalendar.isoDateStringKST(for: date)
        let todayAPIKey = KMACalendar.baseDateString(for: date)
        let available = Set(payload.value.lazy.filter {
            $0.fcstDate == todayAPIKey && ($0.category == "TMN" || $0.category == "TMX")
                && KMACalendar.parseKST(dateString: $0.fcstDate, timeString: $0.fcstTime) != nil
                && KMAValueDecoder.decodeTemperature($0.fcstValue) != nil
        }.map(\.category))
        let minMissing = !available.contains("TMN") && officialExtremum(cachedToday?.minTemperature, for: today) == nil
        let maxMissing = !available.contains("TMX") && officialExtremum(cachedToday?.maxTemperature, for: today) == nil
        return minMissing || maxMissing
    }

    private static func officialExtremum(_ value: TemperatureExtrema?, for dateKST: String) -> (Double, DataProvenance)? {
        guard let value, value.source == .shortTermDailyExtrema, let validAt = value.provenance.validAt,
              KMACalendar.isoDateStringKST(for: validAt) == dateKST else { return nil }
        return (value.valueCelsius, value.provenance)
    }

    /// 단기·초단기·중기 예보 회차가 이미 최신인 경우, 초단기실황(`getUltraSrtNcst`) 1건만 갱신해 기존 예보와 결합한다.
    /// 실황 요청 자체가 실패한 경우 상위 계층이 실패 및 캐시 폴백으로 정확히 판정하도록 빈 실패 스냅샷을 반환한다.
    public static func normalizeNowcastOnly(
        nowcastResult: Result<KMACollectedPayloads.TimedPayload<[KMANowcastRawItem]>, KMAUpstreamError>,
        existingSnapshot: WeatherSnapshot,
        generatedAt: Date
    ) -> WeatherSnapshot {
        let (rawCurrent, currentStatus) = buildCurrentConditions(
            nowcastResult: nowcastResult,
            ultraBuckets: [:],
            shortBuckets: [:],
            referenceDate: generatedAt
        )

        guard let rawCurrent else {
            let reason: WeatherFailureKind = {
                if case .unavailable(let r) = currentStatus { return r }
                return .temporaryUpstreamFailure
            }()
            return WeatherSnapshot(
                schemaVersion: WeatherSnapshot.currentSchemaVersion,
                grid: existingSnapshot.grid,
                midTermRegion: existingSnapshot.midTermRegion,
                generatedAt: generatedAt,
                current: nil,
                hourly: [],
                daily: [],
                midTermOutlook: nil,
                sectionStatuses: WeatherSectionStatuses(
                    current: currentStatus,
                    hourly: .unavailable(reason: reason),
                    daily: .unavailable(reason: reason),
                    midTermOutlook: .unavailable(reason: .notRequested)
                )
            )
        }

        let supplementedCurrent = supplementSkyFromExistingHourly(
            current: rawCurrent,
            existingHourly: existingSnapshot.hourly,
            referenceDate: generatedAt
        )

        return WeatherSnapshot(
            schemaVersion: WeatherSnapshot.currentSchemaVersion,
            grid: existingSnapshot.grid,
            midTermRegion: existingSnapshot.midTermRegion,
            generatedAt: generatedAt,
            current: supplementedCurrent,
            hourly: existingSnapshot.hourly,
            daily: existingSnapshot.daily,
            midTermOutlook: existingSnapshot.midTermOutlook,
            sectionStatuses: WeatherSectionStatuses(
                current: currentStatus,
                hourly: existingSnapshot.sectionStatuses.hourly,
                daily: existingSnapshot.sectionStatuses.daily,
                midTermOutlook: existingSnapshot.sectionStatuses.midTermOutlook
            )
        )
    }

    /// 중기예보(06·18시 회차)가 이미 최신이어서 호출을 생략했을 때, 새로 정규화된 단기·초단기 스냅샷 뒤에 기존 중기 일별 예보·전망을 보존한다.
    public static func preservingFreshMidTerm(
        into incoming: WeatherSnapshot,
        from existing: WeatherSnapshot
    ) -> WeatherSnapshot {
        if incoming.current == nil && incoming.hourly.isEmpty && incoming.daily.isEmpty {
            return incoming
        }

        let coveredDates = Set(incoming.daily.map(\.dateKST))
        let maxIncomingDay = incoming.daily.map(\.startOfDayKST).max()
        let preservedMidDays = existing.daily.filter { day in
            guard !coveredDates.contains(day.dateKST) else { return false }
            let isMidDay = day.provenances.contains {
                $0.product == .midTermLandForecast || $0.product == .midTermTemperatureForecast
            }
            guard isMidDay else { return false }
            if let maxIncomingDay {
                return day.startOfDayKST > maxIncomingDay
            }
            return true
        }

        let combinedDaily = (incoming.daily + preservedMidDays).sorted { $0.startOfDayKST < $1.startOfDayKST }
        let resolvedDailyStatus: WeatherSectionAvailability = {
            if !combinedDaily.isEmpty, case .partial = incoming.sectionStatuses.daily, !preservedMidDays.isEmpty {
                return .available
            }
            return incoming.sectionStatuses.daily
        }()

        return WeatherSnapshot(
            schemaVersion: WeatherSnapshot.currentSchemaVersion,
            grid: incoming.grid,
            midTermRegion: incoming.midTermRegion ?? existing.midTermRegion,
            generatedAt: incoming.generatedAt,
            current: incoming.current,
            hourly: incoming.hourly,
            daily: combinedDaily,
            midTermOutlook: incoming.midTermOutlook ?? existing.midTermOutlook,
            sectionStatuses: WeatherSectionStatuses(
                current: incoming.sectionStatuses.current,
                hourly: incoming.sectionStatuses.hourly,
                daily: resolvedDailyStatus,
                midTermOutlook: incoming.midTermOutlook != nil
                    ? incoming.sectionStatuses.midTermOutlook
                    : existing.sectionStatuses.midTermOutlook
            )
        )
    }

    private static func supplementSkyFromExistingHourly(
        current: CurrentConditions,
        existingHourly: [HourlyForecast],
        referenceDate: Date
    ) -> CurrentConditions {
        if current.condition.sky != nil {
            return current
        }

        var candidateHours: [Date] = [current.observedAt]
        let refComps = KMACalendar.components(for: referenceDate)
        if let y = refComps.year, let m = refComps.month, let d = refComps.day, let h = refComps.hour,
           let refHourFloor = KMACalendar.makeDateKST(year: y, month: m, day: d, hour: h, minute: 0) {
            if !candidateHours.contains(refHourFloor) {
                candidateHours.append(refHourFloor)
            }
            let nextHour = KMACalendar.addingHoursKST(1, to: refHourFloor)
            if !candidateHours.contains(nextHour) {
                candidateHours.append(nextHour)
            }
        }

        let byDate = Dictionary(uniqueKeysWithValues: existingHourly.map { ($0.validAt, $0) })
        for target in candidateHours {
            if let slot = byDate[target], let sky = slot.condition.sky {
                let skyProv = slot.condition.skyProvenance ?? slot.primaryProvenance
                let updatedCondition = WeatherCondition(
                    sky: sky,
                    precipitation: current.condition.precipitation,
                    lightning: current.condition.lightning ?? slot.condition.lightning,
                    skyProvenance: skyProv
                )
                return CurrentConditions(
                    observedAt: current.observedAt,
                    temperatureCelsius: current.temperatureCelsius,
                    apparentTemperature: current.apparentTemperature,
                    humidityPercent: current.humidityPercent,
                    precipitationType: current.precipitationType,
                    hourlyPrecipitation: current.hourlyPrecipitation,
                    wind: current.wind,
                    condition: updatedCondition,
                    provenance: current.provenance
                )
            }
        }
        return current
    }

    // MARK: - 예보 버킷 분해

    private static func parseForecastBuckets(
        from outcome: Result<KMACollectedPayloads.TimedPayload<[KMAForecastRawItem]>, KMAUpstreamError>,
        product: WeatherProduct
    ) -> (buckets: [Date: RawSlotBucket], extremaByDateKST: [String: ShortTermDailyExtremaBucket]) {
        guard case .success(let payload) = outcome else {
            return ([:], [:])
        }

        var buckets: [Date: RawSlotBucket] = [:]
        var extremaByDate: [String: ShortTermDailyExtremaBucket] = [:]

        for item in payload.value {
            guard let validAt = KMACalendar.parseKST(dateString: item.fcstDate, timeString: item.fcstTime) else {
                continue
            }
            var bucket = buckets[validAt] ?? RawSlotBucket(
                validAt: validAt,
                product: product,
                issuedAt: payload.slot.issuedAt,
                fetchedAt: payload.fetchedAt,
                isMockData: payload.isMockData
            )

            let dateKST = KMACalendar.isoDateStringKST(for: validAt)
            let prov = DataProvenance(
                product: product,
                issuedAt: payload.slot.issuedAt,
                observedAt: nil,
                validAt: validAt,
                fetchedAt: payload.fetchedAt,
                isMockData: payload.isMockData
            )

            switch item.category {
            case "T1H", "TMP":
                if let temp = KMAValueDecoder.decodeTemperature(item.fcstValue) {
                    bucket.temperature = temp
                }
            case "TMN":
                if let tmn = KMAValueDecoder.decodeTemperature(item.fcstValue) {
                    bucket.dailyMinTemp = tmn
                    var ext = extremaByDate[dateKST] ?? ShortTermDailyExtremaBucket()
                    ext.tmn = (tmn, prov)
                    extremaByDate[dateKST] = ext
                }
            case "TMX":
                if let tmx = KMAValueDecoder.decodeTemperature(item.fcstValue) {
                    bucket.dailyMaxTemp = tmx
                    var ext = extremaByDate[dateKST] ?? ShortTermDailyExtremaBucket()
                    ext.tmx = (tmx, prov)
                    extremaByDate[dateKST] = ext
                }
            case "SKY":
                if let sky = KMAValueDecoder.decodeSkyCondition(item.fcstValue) {
                    bucket.sky = sky
                }
            case "PTY":
                if let pty = KMAValueDecoder.decodePrecipitationType(item.fcstValue) {
                    bucket.pty = pty
                }
            case "LGT":
                if let lgt = KMAValueDecoder.decodeLightning(item.fcstValue) {
                    bucket.lightning = lgt
                }
            case "POP":
                if let pop = KMAValueDecoder.decodePercentage(item.fcstValue) {
                    bucket.pop = pop
                }
            case "RN1", "PCP":
                let pcp = KMAValueDecoder.decodePrecipitationAmount(item.fcstValue)
                if pcp.isAvailable {
                    bucket.precipitation = pcp
                }
            case "SNO":
                let sno = KMAValueDecoder.decodeSnowfallAmount(item.fcstValue)
                if sno.isAvailable {
                    bucket.snowfall = sno
                }
            case "REH":
                if let reh = KMAValueDecoder.decodePercentage(item.fcstValue) {
                    bucket.humidity = reh
                }
            case "WSD":
                let wsd = KMAValueDecoder.decodeWindSpeed(item.fcstValue)
                if case .unavailable = wsd {} else {
                    bucket.windSpeed = wsd
                }
            case "VEC":
                if let vec = KMAValueDecoder.decodeWindDirection(item.fcstValue) {
                    bucket.windDirection = vec
                }
            case "UUU":
                if let uuu = KMAValueDecoder.decodeWindComponent(item.fcstValue) {
                    bucket.eastWestWind = uuu
                }
            case "VVV":
                if let vvv = KMAValueDecoder.decodeWindComponent(item.fcstValue) {
                    bucket.northSouthWind = vvv
                }
            case "WAV":
                if let wav = KMAValueDecoder.decodeWaveHeight(item.fcstValue) {
                    bucket.waveHeight = wav
                }
            default:
                break
            }

            buckets[validAt] = bucket
        }

        return (buckets, extremaByDate)
    }

    // MARK: - 실황 정규화

    static func historyObservation(
        from payload: KMACollectedPayloads.TimedPayload<[KMANowcastRawItem]>
    ) -> CurrentConditions? {
        buildCurrentConditions(nowcastResult: .success(payload), ultraBuckets: [:], shortBuckets: [:],
                               referenceDate: payload.slot.issuedAt).0
    }

    static func historyForecasts(
        from payload: KMACollectedPayloads.TimedPayload<[KMAForecastRawItem]>,
        within hours: Range<Date>
    ) -> [HourlyForecast] {
        let buckets = parseForecastBuckets(from: .success(payload), product: .shortTermForecast).buckets
        return buckets.values.filter { hours.contains($0.validAt) && $0.hasHourlyWeatherElement }
            .map { buildMergedSlot(primary: $0, supplement: nil) }
    }

    private static func buildCurrentConditions(
        nowcastResult: Result<KMACollectedPayloads.TimedPayload<[KMANowcastRawItem]>, KMAUpstreamError>,
        ultraBuckets: [Date: RawSlotBucket],
        shortBuckets: [Date: RawSlotBucket],
        referenceDate: Date
    ) -> (CurrentConditions?, WeatherSectionAvailability) {
        switch nowcastResult {
        case .failure(let error):
            return (nil, .unavailable(reason: error.failureKind))

        case .success(let payload):
            let observedAt = payload.slot.issuedAt
            var temp: Double?
            var reh: Int?
            var pty: PrecipitationType?
            var rn1: PrecipitationAmount = .unavailable
            var wsd: WindSpeedValue = .unavailable
            var vec: Double?
            var uuu: Double?
            var vvv: Double?

            for item in payload.value {
                switch item.category {
                case "T1H":
                    temp = KMAValueDecoder.decodeTemperature(item.obsrValue) ?? temp
                case "REH":
                    reh = KMAValueDecoder.decodePercentage(item.obsrValue) ?? reh
                case "PTY":
                    pty = KMAValueDecoder.decodePrecipitationType(item.obsrValue) ?? pty
                case "RN1":
                    let parsed = KMAValueDecoder.decodePrecipitationAmount(item.obsrValue)
                    if parsed.isAvailable { rn1 = parsed }
                case "WSD":
                    let parsed = KMAValueDecoder.decodeWindSpeed(item.obsrValue)
                    if case .unavailable = parsed {} else { wsd = parsed }
                case "VEC":
                    vec = KMAValueDecoder.decodeWindDirection(item.obsrValue) ?? vec
                case "UUU":
                    uuu = KMAValueDecoder.decodeWindComponent(item.obsrValue) ?? uuu
                case "VVV":
                    vvv = KMAValueDecoder.decodeWindComponent(item.obsrValue) ?? vvv
                default:
                    break
                }
            }

            let hasAnyObservedMetric = temp != nil
                || reh != nil
                || pty != nil
                || rn1.isAvailable
                || wsd.exactMetersPerSecond != nil
                || vec != nil

            guard hasAnyObservedMetric else {
                // 모든 실황 카테고리가 결측(-900/+900 등)인 해상·미지원 격자
                return (nil, .unavailable(reason: .unsupportedGrid))
            }

            // 실황에는 SKY가 없으므로 해당 관측 시각 또는 현재 정시를 포함하는 최신 예보에서 하늘 상태를 보완하고 출처를 기록한다.
            let skyMatch = findMatchingForecastSky(
                for: observedAt,
                referenceDate: referenceDate,
                ultraBuckets: ultraBuckets,
                shortBuckets: shortBuckets
            )

            let wind = WindVector(
                directionDegrees: vec,
                speed: wsd,
                eastWestComponent: uuu,
                northSouthComponent: vvv
            )

            let apparent = ApparentTemperatureCalculator.calculate(
                temperatureCelsius: temp,
                humidityPercent: reh,
                windSpeed: wsd,
                at: observedAt
            )

            let provenance = DataProvenance(
                product: .ultraShortNowcast,
                issuedAt: payload.slot.issuedAt,
                observedAt: observedAt,
                validAt: observedAt,
                fetchedAt: payload.fetchedAt,
                isMockData: payload.isMockData
            )

            let condition = WeatherCondition(
                sky: skyMatch?.sky,
                precipitation: pty,
                lightning: skyMatch?.lightning,
                skyProvenance: skyMatch?.provenance
            )

            let current = CurrentConditions(
                observedAt: observedAt,
                temperatureCelsius: temp,
                apparentTemperature: apparent,
                humidityPercent: reh,
                precipitationType: pty,
                hourlyPrecipitation: rn1,
                wind: wind,
                condition: condition,
                provenance: provenance
            )
            return (current, .available)
        }
    }

    private static func findMatchingForecastSky(
        for observedAt: Date,
        referenceDate: Date,
        ultraBuckets: [Date: RawSlotBucket],
        shortBuckets: [Date: RawSlotBucket]
    ) -> (sky: SkyCondition, lightning: LightningStatus?, provenance: DataProvenance)? {
        let candidateHours: [Date] = {
            var list = [observedAt]
            let refComps = KMACalendar.components(for: referenceDate)
            if let y = refComps.year, let m = refComps.month, let d = refComps.day, let h = refComps.hour,
               let refHourFloor = KMACalendar.makeDateKST(year: y, month: m, day: d, hour: h, minute: 0) {
                if !list.contains(refHourFloor) {
                    list.append(refHourFloor)
                }
                let nextHour = KMACalendar.addingHoursKST(1, to: refHourFloor)
                if !list.contains(nextHour) {
                    list.append(nextHour)
                }
            }
            return list
        }()

        for target in candidateHours {
            if let ultra = ultraBuckets[target], let sky = ultra.sky {
                return (sky, ultra.lightning, ultra.makeProvenance())
            }
        }
        for target in candidateHours {
            if let short = shortBuckets[target], let sky = short.sky {
                return (sky, nil, short.makeProvenance())
            }
        }
        return nil
    }

    // MARK: - 시간별 병합

    private static func mergeHourlyBuckets(
        ultraBuckets: [Date: RawSlotBucket],
        shortBuckets: [Date: RawSlotBucket]
    ) -> [HourlyForecast] {
        let ultraValidDates = ultraBuckets.values
            .filter(\.hasHourlyWeatherElement)
            .map(\.validAt)
        let maxUltraValidAt = ultraValidDates.max()

        let allValidDates = Set(ultraBuckets.keys).union(shortBuckets.keys).sorted()
        var results: [HourlyForecast] = []

        for validAt in allValidDates {
            if let ultra = ultraBuckets[validAt], ultra.hasHourlyWeatherElement {
                let short = shortBuckets[validAt]
                results.append(buildMergedSlot(primary: ultra, supplement: short))
            } else if let maxUltraValidAt, validAt <= maxUltraValidAt {
                // 초단기 유효 구간 내부에 초단기 슬롯이 비어 있으면 단기가 있는 경우 단기 슬롯 사용
                if let short = shortBuckets[validAt], short.hasHourlyWeatherElement {
                    results.append(buildMergedSlot(primary: short, supplement: nil))
                }
            } else if let short = shortBuckets[validAt], short.hasHourlyWeatherElement {
                results.append(buildMergedSlot(primary: short, supplement: nil))
            }
        }

        return results
    }

    private static func buildMergedSlot(
        primary: RawSlotBucket,
        supplement: RawSlotBucket?
    ) -> HourlyForecast {
        var supplemented: [SupplementedFieldProvenance] = []
        let suppProv = supplement?.makeProvenance()

        func pick<T>(_ primaryVal: T?, _ suppVal: T?, field: SupplementedFieldProvenance.Field) -> T? {
            if let primaryVal { return primaryVal }
            if let suppVal, let suppProv {
                supplemented.append(SupplementedFieldProvenance(field: field, provenance: suppProv))
                return suppVal
            }
            return nil
        }

        let temp = pick(primary.temperature, supplement?.temperature, field: .temperature)
        let sky = pick(primary.sky, supplement?.sky, field: .sky)
        let pty = pick(primary.pty, supplement?.pty, field: .precipitationType)
        let pop = pick(primary.pop, supplement?.pop, field: .precipitationProbability)
        let reh = pick(primary.humidity, supplement?.humidity, field: .humidity)
        let wav = pick(primary.waveHeight, supplement?.waveHeight, field: .waveHeight)

        let precip: PrecipitationAmount
        if primary.precipitation.isAvailable {
            precip = primary.precipitation
        } else if let suppPcp = supplement?.precipitation, suppPcp.isAvailable, let suppProv {
            supplemented.append(SupplementedFieldProvenance(field: .hourlyPrecipitation, provenance: suppProv))
            precip = suppPcp
        } else {
            precip = .unavailable
        }

        let snow: SnowfallAmount
        if primary.snowfall.isAvailable {
            snow = primary.snowfall
        } else if let suppSno = supplement?.snowfall, suppSno.isAvailable, let suppProv {
            supplemented.append(SupplementedFieldProvenance(field: .hourlySnowfall, provenance: suppProv))
            snow = suppSno
        } else {
            snow = .unavailable
        }

        let (wind, didSupplementWind) = mergeSlotWind(primary: primary, supplement: supplement)
        if didSupplementWind, let suppProv {
            supplemented.append(SupplementedFieldProvenance(field: .wind, provenance: suppProv))
        }

        let apparent = ApparentTemperatureCalculator.calculate(
            temperatureCelsius: temp,
            humidityPercent: reh,
            windSpeed: wind.speed,
            at: primary.validAt
        )

        let skyProv = (primary.sky == nil && supplement?.sky != nil) ? suppProv : nil
        let condition = WeatherCondition(
            sky: sky,
            precipitation: pty,
            lightning: primary.lightning ?? supplement?.lightning,
            skyProvenance: skyProv
        )

        return HourlyForecast(
            validAt: primary.validAt,
            temperatureCelsius: temp,
            apparentTemperature: apparent,
            condition: condition,
            precipitationProbabilityPercent: pop,
            hourlyPrecipitation: precip,
            hourlySnowfall: snow,
            humidityPercent: reh,
            wind: wind,
            waveHeightMeters: wav,
            primaryProvenance: primary.makeProvenance(),
            supplementedFields: supplemented
        )
    }

    private static func mergeSlotWind(
        primary: RawSlotBucket,
        supplement: RawSlotBucket?
    ) -> (wind: WindVector, didSupplement: Bool) {
        var didSupplement = false
        let windSpeed: WindSpeedValue
        if case .unavailable = primary.windSpeed {
            if let suppWsd = supplement?.windSpeed {
                if case .unavailable = suppWsd {
                    windSpeed = .unavailable
                } else {
                    windSpeed = suppWsd
                    didSupplement = true
                }
            } else {
                windSpeed = .unavailable
            }
        } else {
            windSpeed = primary.windSpeed
        }

        let windDir: Double?
        if let dir = primary.windDirection {
            windDir = dir
        } else if let suppDir = supplement?.windDirection {
            windDir = suppDir
            didSupplement = true
        } else {
            windDir = nil
        }

        let vector = WindVector(
            directionDegrees: windDir,
            speed: windSpeed,
            eastWestComponent: primary.eastWestWind ?? supplement?.eastWestWind,
            northSouthComponent: primary.northSouthWind ?? supplement?.northSouthWind
        )
        return (vector, didSupplement)
    }

    private static func computeHourlyStatus(
        mergedHourly: [HourlyForecast],
        ultraOutcome: Result<KMACollectedPayloads.TimedPayload<[KMAForecastRawItem]>, KMAUpstreamError>,
        shortOutcome: Result<KMACollectedPayloads.TimedPayload<[KMAForecastRawItem]>, KMAUpstreamError>
    ) -> WeatherSectionAvailability {
        if mergedHourly.isEmpty {
            if case .failure(let err) = shortOutcome {
                return .unavailable(reason: err.failureKind)
            }
            if case .failure(let err) = ultraOutcome {
                return .unavailable(reason: err.failureKind)
            }
            return .unavailable(reason: .unsupportedGrid)
        }
        if case .failure(let err) = ultraOutcome {
            return .partial(reason: err.failureKind)
        }
        if case .failure(let err) = shortOutcome {
            return .partial(reason: err.failureKind)
        }
        return .available
    }

    // MARK: - 일별 예보 병합 (단기 + 중기, KST 자정 기준)

    private static func buildDailyForecasts(
        grid: GridCoordinate,
        midTermRegion: MidTermRegionCode?,
        referenceDate: Date,
        current: CurrentConditions?,
        ultraBuckets: [Date: RawSlotBucket],
        shortBuckets: [Date: RawSlotBucket],
        shortExtremaByDate: [String: ShortTermDailyExtremaBucket],
        shortOutcome: Result<KMACollectedPayloads.TimedPayload<[KMAForecastRawItem]>, KMAUpstreamError>,
        midLandOutcome: Result<KMACollectedPayloads.TimedPayload<KMAMidLandRawItem>, KMAUpstreamError>?,
        midTempOutcome: Result<KMACollectedPayloads.TimedPayload<KMAMidTemperatureRawItem>, KMAUpstreamError>?
    ) -> ([DailyForecast], WeatherSectionAvailability) {
        let today = KMACalendar.startOfDayKST(for: referenceDate)
        var shortDailyByDate = buildShortTermDailyMap(
            grid: grid,
            shortBuckets: shortBuckets,
            shortExtremaByDate: shortExtremaByDate,
            today: today
        )
        supplementTodayAllDayConditionIfNeeded(
            in: &shortDailyByDate,
            grid: grid,
            today: today,
            current: current,
            ultraBuckets: ultraBuckets
        )

        let midDailyByDate = buildMidTermDailyMap(
            region: midTermRegion,
            midLandOutcome: midLandOutcome,
            midTempOutcome: midTempOutcome
        )

        let allDateKeys = Set(shortDailyByDate.keys).union(midDailyByDate.keys).sorted()
        var mergedList: [DailyForecast] = []
        mergedList.reserveCapacity(allDateKeys.count)

        for dateKey in allDateKeys {
            switch (shortDailyByDate[dateKey], midDailyByDate[dateKey]) {
            case (let shortDay?, nil):
                mergedList.append(shortDay)
            case (nil, let midDay?):
                mergedList.append(midDay)
            case (let shortDay?, let midDay?):
                mergedList.append(
                    mergeBoundaryDailyForecast(
                        dateKey: dateKey,
                        shortDay: shortDay,
                        midDay: midDay,
                        grid: grid,
                        midTermRegion: midTermRegion
                    )
                )
            case (nil, nil):
                break
            }
        }

        mergedList.sort { $0.startOfDayKST < $1.startOfDayKST }
        let availability = resolveDailySectionAvailability(
            mergedDays: mergedList,
            shortOutcome: shortOutcome,
            midLandOutcome: midLandOutcome,
            midTempOutcome: midTempOutcome
        )
        return (mergedList, availability)
    }

    private static func supplementTodayAllDayConditionIfNeeded(
        in shortDailyByDate: inout [String: DailyForecast],
        grid: GridCoordinate,
        today: Date,
        current: CurrentConditions?,
        ultraBuckets: [Date: RawSlotBucket]
    ) {
        let todayKey = KMACalendar.isoDateStringKST(for: today)
        let shortToday = shortDailyByDate[todayKey]
        guard shortToday?.allDayCondition == nil else { return }

        let tomorrow = KMACalendar.addingDaysKST(1, to: today)
        let todayRange = today..<tomorrow
        let todayUltraSlots = ultraBuckets.values
            .filter { todayRange.contains($0.validAt) }
            .sorted { $0.validAt < $1.validAt }
        let observedToday = current.flatMap { todayRange.contains($0.observedAt) ? $0 : nil }

        let forecastCondition = summarizeCondition(from: todayUltraSlots).flatMap {
            $0.representativeSummary == .unknown ? nil : $0
        }
        let observedCondition = observedToday.map { observation -> WeatherCondition in
            let condition = observation.condition
            if let skyTime = condition.skyProvenance?.validAt, !todayRange.contains(skyTime) {
                return WeatherCondition(precipitation: observation.precipitationType)
            }
            return condition
        }

        let hasKnownObservedCondition = observedCondition.map { $0.representativeSummary != .unknown } ?? false
        guard forecastCondition != nil || observedToday?.temperatureCelsius != nil || hasKnownObservedCondition else {
            return
        }

        let resolvedCondition = forecastCondition ?? observedCondition
        let supplementalSources: [DataProvenance] = {
            if forecastCondition != nil {
                return todayUltraSlots.first.map { [$0.makeProvenance()] } ?? []
            }
            return [observedToday?.provenance, observedCondition?.skyProvenance].compactMap { $0 }
        }()

        shortDailyByDate[todayKey] = DailyForecast(
            dateKST: todayKey,
            startOfDayKST: today,
            resolution: .grid5km(grid),
            minTemperature: shortToday?.minTemperature,
            maxTemperature: shortToday?.maxTemperature,
            morning: shortToday?.morning,
            afternoon: shortToday?.afternoon,
            allDayCondition: resolvedCondition,
            maxPrecipitationProbabilityPercent: shortToday?.maxPrecipitationProbabilityPercent,
            provenances: (shortToday?.provenances ?? []) + supplementalSources
        )
    }

    /// 경계 날짜 병합: 단기 격자 값을 우선하되, 단기에 빠진 반일·최고/최저 기온만 중기 광역 값으로 보완하고 해상도를 명시한다.
    private static func mergeBoundaryDailyForecast(
        dateKey: String,
        shortDay: DailyForecast,
        midDay: DailyForecast,
        grid: GridCoordinate,
        midTermRegion: MidTermRegionCode?
    ) -> DailyForecast {
        let usedMidMin = shortDay.minTemperature == nil && midDay.minTemperature != nil
        let usedMidMax = shortDay.maxTemperature == nil && midDay.maxTemperature != nil
        let usedMidMorning = shortDay.morning == nil && midDay.morning != nil
        let usedMidAfternoon = shortDay.afternoon == nil && midDay.afternoon != nil
        let usedMidAllDay = shortDay.allDayCondition == nil
            && shortDay.morning == nil
            && shortDay.afternoon == nil
            && midDay.allDayCondition != nil

        let didMergeRegional = usedMidMin || usedMidMax || usedMidMorning || usedMidAfternoon || usedMidAllDay
        let resolution: ForecastSpatialResolution
        if didMergeRegional, let region = midTermRegion {
            resolution = .mergedGridAndRegional(
                grid: grid,
                landRegId: region.landRegId,
                temperatureRegId: region.temperatureRegId
            )
        } else {
            resolution = shortDay.resolution
        }

        let morning = shortDay.morning ?? midDay.morning
        let afternoon = shortDay.afternoon ?? midDay.afternoon
        let allDay = shortDay.allDayCondition ?? (morning == nil && afternoon == nil ? midDay.allDayCondition : nil)

        let maxPopCandidates = [
            shortDay.maxPrecipitationProbabilityPercent,
            usedMidMorning ? midDay.morning?.precipitationProbabilityPercent : nil,
            usedMidAfternoon ? midDay.afternoon?.precipitationProbabilityPercent : nil,
        ].compactMap { $0 }

        var provenances = shortDay.provenances
        if didMergeRegional {
            for p in midDay.provenances where !provenances.contains(p) {
                provenances.append(p)
            }
        }

        return DailyForecast(
            dateKST: dateKey,
            startOfDayKST: shortDay.startOfDayKST,
            resolution: resolution,
            minTemperature: shortDay.minTemperature ?? midDay.minTemperature,
            maxTemperature: shortDay.maxTemperature ?? midDay.maxTemperature,
            morning: morning,
            afternoon: afternoon,
            allDayCondition: allDay,
            maxPrecipitationProbabilityPercent: maxPopCandidates.max() ?? shortDay.maxPrecipitationProbabilityPercent,
            provenances: provenances
        )
    }

    private static func resolveDailySectionAvailability(
        mergedDays: [DailyForecast],
        shortOutcome: Result<KMACollectedPayloads.TimedPayload<[KMAForecastRawItem]>, KMAUpstreamError>,
        midLandOutcome: Result<KMACollectedPayloads.TimedPayload<KMAMidLandRawItem>, KMAUpstreamError>?,
        midTempOutcome: Result<KMACollectedPayloads.TimedPayload<KMAMidTemperatureRawItem>, KMAUpstreamError>?
    ) -> WeatherSectionAvailability {
        if mergedDays.isEmpty {
            if case .failure(let err) = shortOutcome {
                return .unavailable(reason: err.failureKind)
            }
            return .unavailable(reason: .noData)
        }
        if case .failure(let err) = shortOutcome {
            return .partial(reason: err.failureKind)
        }
        if let midLandOutcome, case .failure(let err) = midLandOutcome {
            return .partial(reason: err.failureKind)
        }
        if let midTempOutcome, case .failure(let err) = midTempOutcome {
            return .partial(reason: err.failureKind)
        }
        return .available
    }

    private static func buildShortTermDailyMap(
        grid: GridCoordinate,
        shortBuckets: [Date: RawSlotBucket],
        shortExtremaByDate: [String: ShortTermDailyExtremaBucket],
        today: Date
    ) -> [String: DailyForecast] {
        var slotsByDate: [String: [RawSlotBucket]] = [:]
        for bucket in shortBuckets.values where bucket.hasHourlyWeatherElement {
            let dateKey = KMACalendar.isoDateStringKST(for: bucket.validAt)
            slotsByDate[dateKey, default: []].append(bucket)
        }

        let allDates = Set(slotsByDate.keys).union(shortExtremaByDate.keys)
        var result: [String: DailyForecast] = [:]

        for dateKey in allDates {
            let datedSlots = (slotsByDate[dateKey] ?? []).sorted { $0.validAt < $1.validAt }
            let extrema = shortExtremaByDate[dateKey]

            guard let sampleDate = datedSlots.first?.validAt ?? extrema?.tmn?.1.validAt ?? extrema?.tmx?.1.validAt else {
                continue
            }
            let startOfDay = KMACalendar.startOfDayKST(for: sampleDate)
            let isMidnightTail = startOfDay > today && datedSlots.count == 1 && datedSlots.first?.validAt == startOfDay
            let slots = isMidnightTail ? [] : datedSlots

            let amSlots = slots.filter { KMACalendar.hourKST(for: $0.validAt) < 12 }
            let pmSlots = slots.filter { KMACalendar.hourKST(for: $0.validAt) >= 12 }

            let (minTemp, maxTemp) = resolveShortTermDailyExtrema(
                extrema: extrema,
                slots: slots,
                startOfDay: startOfDay
            )

            let morning = summarizeHalfDay(from: amSlots)
            let afternoon = summarizeHalfDay(from: pmSlots)
            let allDay = summarizeCondition(from: slots)
            let maxPop = slots.compactMap(\.pop).max()

            // 미래 종단 날짜의 자정 슬롯은 일별 대표값으로 사용하지 않는다.
            if slots.isEmpty && minTemp == nil && maxTemp == nil {
                continue
            }

            var provenances: [DataProvenance] = []
            if let firstSlot = slots.first {
                provenances.append(DataProvenance(
                    product: .shortTermForecast,
                    issuedAt: firstSlot.issuedAt,
                    observedAt: nil,
                    validAt: startOfDay,
                    fetchedAt: firstSlot.fetchedAt,
                    isMockData: firstSlot.isMockData
                ))
            }
            for provenance in [extrema?.tmn?.1, extrema?.tmx?.1].compactMap({ $0 })
                where !provenances.contains(provenance) {
                provenances.append(provenance)
            }

            result[dateKey] = DailyForecast(
                dateKST: dateKey,
                startOfDayKST: startOfDay,
                resolution: .grid5km(grid),
                minTemperature: minTemp,
                maxTemperature: maxTemp,
                morning: morning,
                afternoon: afternoon,
                allDayCondition: allDay,
                maxPrecipitationProbabilityPercent: maxPop,
                provenances: provenances
            )
        }

        return result
    }

    /// 공식 TMN/TMX를 우선 사용하고, 누락 시 해당 날짜 24개 KST 정시 기온이 모두 존재할 때만 시간별 극값을 도출한다.
    private static func resolveShortTermDailyExtrema(
        extrema: ShortTermDailyExtremaBucket?,
        slots: [RawSlotBucket],
        startOfDay: Date
    ) -> (min: TemperatureExtrema?, max: TemperatureExtrema?) {
        let slotTemps = slots.compactMap { slot -> (celsius: Double, provenance: DataProvenance)? in
            guard let t = slot.temperature else { return nil }
            return (t, slot.makeProvenance())
        }
        let coveredHours = Set(slotTemps.map { $0.provenance.validAt })
        let hasFullDayCoverage = (0..<24).allSatisfy {
            coveredHours.contains(KMACalendar.addingHoursKST($0, to: startOfDay))
        }

        let minTemp: TemperatureExtrema?
        if let (tmn, prov) = extrema?.tmn {
            minTemp = TemperatureExtrema(valueCelsius: tmn, source: .shortTermDailyExtrema, provenance: prov)
        } else if hasFullDayCoverage, let minPair = slotTemps.min(by: { $0.celsius < $1.celsius }) {
            minTemp = TemperatureExtrema(
                valueCelsius: minPair.celsius,
                source: .shortTermFullDaySlots(slotCount: slotTemps.count),
                provenance: minPair.provenance
            )
        } else {
            minTemp = nil
        }

        let maxTemp: TemperatureExtrema?
        if let (tmx, prov) = extrema?.tmx {
            maxTemp = TemperatureExtrema(valueCelsius: tmx, source: .shortTermDailyExtrema, provenance: prov)
        } else if hasFullDayCoverage, let maxPair = slotTemps.max(by: { $0.celsius < $1.celsius }) {
            maxTemp = TemperatureExtrema(
                valueCelsius: maxPair.celsius,
                source: .shortTermFullDaySlots(slotCount: slotTemps.count),
                provenance: maxPair.provenance
            )
        } else {
            maxTemp = nil
        }

        return (minTemp, maxTemp)
    }

    private static func buildMidTermDailyMap(
        region: MidTermRegionCode?,
        midLandOutcome: Result<KMACollectedPayloads.TimedPayload<KMAMidLandRawItem>, KMAUpstreamError>?,
        midTempOutcome: Result<KMACollectedPayloads.TimedPayload<KMAMidTemperatureRawItem>, KMAUpstreamError>?
    ) -> [String: DailyForecast] {
        guard let region else { return [:] }

        let landPayload: KMACollectedPayloads.TimedPayload<KMAMidLandRawItem>? = {
            if let midLandOutcome, case .success(let value) = midLandOutcome { return value }
            return nil
        }()
        let tempPayload: KMACollectedPayloads.TimedPayload<KMAMidTemperatureRawItem>? = {
            if let midTempOutcome, case .success(let value) = midTempOutcome { return value }
            return nil
        }()

        guard landPayload != nil || tempPayload != nil else {
            return [:]
        }

        var byDate: [String: DailyForecast] = [:]

        // 육상과 기온의 최신 회차는 서로 다른 KST 날짜로 되감길 수 있다.
        let landByDate: [Date: KMAMidLandRawItem.DayEntry] = landPayload.map { payload in
            let base = KMACalendar.startOfDayKST(for: payload.slot.issuedAt)
            return Dictionary(uniqueKeysWithValues: payload.value.dayEntries.map { offset, entry in
                (KMACalendar.addingDaysKST(offset, to: base), entry)
            })
        } ?? [:]
        let tempByDate: [Date: KMAMidTemperatureRawItem.DayTemperature] = tempPayload.map { payload in
            let base = KMACalendar.startOfDayKST(for: payload.slot.issuedAt)
            return Dictionary(uniqueKeysWithValues: payload.value.dayTemperatures.map { offset, entry in
                (KMACalendar.addingDaysKST(offset, to: base), entry)
            })
        } ?? [:]

        for targetStartOfDay in Set(landByDate.keys).union(tempByDate.keys) {
            let landDay = landByDate[targetStartOfDay]
            let tempDay = tempByDate[targetStartOfDay]
            let dateKey = KMACalendar.isoDateStringKST(for: targetStartOfDay)

            var provenances: [DataProvenance] = []

            var morning: HalfDayForecast?
            var afternoon: HalfDayForecast?
            var allDayCondition: WeatherCondition?
            var maxPop: Int?

            if let landPayload, let landDay {
                let landProv = DataProvenance(
                    product: .midTermLandForecast,
                    issuedAt: landPayload.slot.issuedAt,
                    observedAt: nil,
                    validAt: targetStartOfDay,
                    fetchedAt: landPayload.fetchedAt,
                    isMockData: landPayload.isMockData
                )
                provenances.append(landProv)

                if let wfAm = landDay.morningWeather.map(KMAValueDecoder.decodeMidTermCondition),
                   wfAm.representativeSummary != .unknown {
                    morning = HalfDayForecast(
                        condition: wfAm,
                        precipitationProbabilityPercent: KMAValueDecoder.validatePercentage(landDay.morningRainProb)
                    )
                }
                if let wfPm = landDay.afternoonWeather.map(KMAValueDecoder.decodeMidTermCondition),
                   wfPm.representativeSummary != .unknown {
                    afternoon = HalfDayForecast(
                        condition: wfPm,
                        precipitationProbabilityPercent: KMAValueDecoder.validatePercentage(landDay.afternoonRainProb)
                    )
                }
                if let wfAll = landDay.allDayWeather.map(KMAValueDecoder.decodeMidTermCondition),
                   wfAll.representativeSummary != .unknown {
                    allDayCondition = wfAll
                }

                let pops = [
                    KMAValueDecoder.validatePercentage(landDay.morningRainProb),
                    KMAValueDecoder.validatePercentage(landDay.afternoonRainProb),
                    KMAValueDecoder.validatePercentage(landDay.allDayRainProb),
                ].compactMap { $0 }
                maxPop = pops.max()
            }

            var minTemp: TemperatureExtrema?
            var maxTemp: TemperatureExtrema?

            if let tempPayload, let tempDay {
                let tempProv = DataProvenance(
                    product: .midTermTemperatureForecast,
                    issuedAt: tempPayload.slot.issuedAt,
                    observedAt: nil,
                    validAt: targetStartOfDay,
                    fetchedAt: tempPayload.fetchedAt,
                    isMockData: tempPayload.isMockData
                )
                provenances.append(tempProv)

                if let minVal = tempDay.minCelsius {
                    minTemp = TemperatureExtrema(
                        valueCelsius: minVal,
                        lowMarginCelsius: tempDay.minLowMargin,
                        highMarginCelsius: tempDay.minHighMargin,
                        source: .midTermRegional(temperatureRegId: region.temperatureRegId),
                        provenance: tempProv
                    )
                }
                if let maxVal = tempDay.maxCelsius {
                    maxTemp = TemperatureExtrema(
                        valueCelsius: maxVal,
                        lowMarginCelsius: tempDay.maxLowMargin,
                        highMarginCelsius: tempDay.maxHighMargin,
                        source: .midTermRegional(temperatureRegId: region.temperatureRegId),
                        provenance: tempProv
                    )
                }
            }

            guard morning != nil || afternoon != nil || allDayCondition != nil || maxPop != nil
                    || minTemp != nil || maxTemp != nil else { continue }
            byDate[dateKey] = DailyForecast(
                dateKST: dateKey,
                startOfDayKST: targetStartOfDay,
                resolution: .regionalMidTerm(
                    landRegId: region.landRegId,
                    temperatureRegId: region.temperatureRegId
                ),
                minTemperature: minTemp,
                maxTemperature: maxTemp,
                morning: morning,
                afternoon: afternoon,
                allDayCondition: allDayCondition,
                maxPrecipitationProbabilityPercent: maxPop,
                provenances: provenances
            )
        }

        return byDate
    }

    private static func buildMidOutlook(
        region: MidTermRegionCode?,
        outcome: Result<KMACollectedPayloads.TimedPayload<KMAMidOutlookRawItem>, KMAUpstreamError>?
    ) -> (MidTermOutlook?, WeatherSectionAvailability) {
        guard let region, let outcome else {
            return (nil, .unavailable(reason: .notRequested))
        }
        switch outcome {
        case .failure(let error):
            return (nil, .unavailable(reason: error.failureKind))
        case .success(let payload):
            guard !payload.value.wfSv.isEmpty else {
                return (nil, .unavailable(reason: .noData))
            }
            let outlook = MidTermOutlook(
                stationId: region.outlookStationId,
                summaryText: payload.value.wfSv,
                provenance: DataProvenance(
                    product: .midTermOutlook,
                    issuedAt: payload.slot.issuedAt,
                    observedAt: nil,
                    validAt: payload.slot.issuedAt,
                    fetchedAt: payload.fetchedAt,
                    isMockData: payload.isMockData
                )
            )
            return (outlook, .available)
        }
    }

    // MARK: - 시간대 요약 도우미

    private static func summarizeHalfDay(from slots: [RawSlotBucket]) -> HalfDayForecast? {
        guard !slots.isEmpty, let condition = summarizeCondition(from: slots) else {
            return nil
        }
        let maxPop = slots.compactMap(\.pop).max()
        return HalfDayForecast(condition: condition, precipitationProbabilityPercent: maxPop)
    }

    private static func summarizeCondition(from slots: [RawSlotBucket]) -> WeatherCondition? {
        guard !slots.isEmpty else { return nil }

        let activePty = slots.compactMap(\.pty).max { severity(of: $0) < severity(of: $1) }
        let dominantSky = slots.compactMap(\.sky).max { severity(of: $0) < severity(of: $1) }
        let maxLightning = slots.compactMap(\.lightning).first(where: \.isPresent)

        if activePty == nil && dominantSky == nil && maxLightning == nil {
            return nil
        }
        return WeatherCondition(
            sky: dominantSky,
            precipitation: activePty,
            lightning: maxLightning,
            skyProvenance: nil
        )
    }

    private static func severity(of pty: PrecipitationType) -> Int {
        switch pty {
        case .none: return 0
        case .unknown: return 1
        case .drizzle: return 2
        case .snowFlurry: return 3
        case .drizzleSnow: return 4
        case .shower: return 5
        case .rain: return 6
        case .rainSnow: return 7
        case .snow: return 8
        }
    }

    private static func severity(of sky: SkyCondition) -> Int {
        switch sky {
        case .clear: return 1
        case .unknown: return 2
        case .partlyCloudy: return 3
        case .overcast: return 4
        }
    }
}
