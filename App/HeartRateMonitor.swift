import CoreBluetooth
import Foundation
import Observation
import SleepCore

/// Connects to the band and passes on its heart rate.
@Observable
final class HeartRateMonitor: NSObject {
    enum Status {
        case off
        case bluetoothOff
        case notAllowed
        case searching
        case connecting
        /// Connected, but nothing has arrived yet.
        case waiting
        /// Connected, and still nothing after a while. Sharing is probably off.
        case silent
        case live
    }

    private(set) var status = Status.off
    private(set) var latest: HeartRateReading?
    private(set) var bandName: String?
    /// What went wrong last, in more detail than `status`. Gone once a heart rate arrives.
    private(set) var problem: String?
    /// Heart rate devices that aren't called Fitbit, in case the band has an unexpected name.
    private(set) var otherDevices: [CBPeripheral] = []

    @ObservationIgnored var onReading: (@MainActor (HeartRateReading) -> Void)?
    @ObservationIgnored var onEvent: (@MainActor (NightEvent, String) -> Void)?

    @ObservationIgnored private var isWanted = false
    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var band: CBPeripheral?
    @ObservationIgnored private var searching: Task<Void, Never>?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    /// When the band last connected or sent something.
    @ObservationIgnored private var lastSign = Date.distantPast
    @ObservationIgnored private var latestPacket = Data()

    private static let heartRateService = CBUUID(string: "180D")
    private static let measurement = CBUUID(string: "2A37")
    private static let savedBandKey = "bandIdentifier"

    #if targetEnvironment(simulator)
    private let fakeBand = FakeBand()
    #endif

    /// Stays connected until `stop()`, also in the background.
    func start() {
        guard !isWanted else { return }
        isWanted = true

        #if targetEnvironment(simulator)
        bandName = "Made-up band"
        fakeBand.start { [weak self] in self?.received($0) }
        #else
        if let central {
            stateChanged(central.state)
        } else {
            status = .searching
            // With this identifier, iOS can start the app again when the band sends something after iOS closed it.
            central = CBCentralManager(
                delegate: self,
                queue: .main,
                options: [CBCentralManagerOptionRestoreIdentifierKey: "SleepAlarm.band"]
            )
        }
        #endif
    }

    func stop() {
        guard isWanted else { return }
        isWanted = false
        stopSearching()
        waiting?.cancel()
        status = .off
        latest = nil
        problem = nil

        #if targetEnvironment(simulator)
        fakeBand.stop()
        #else
        if let central, let band, central.state == .poweredOn {
            central.cancelPeripheralConnection(band)
        }
        #endif
    }

    /// iOS is showing its question about Bluetooth. It does that when the app uses Bluetooth for the first time.
    var isWaitingForPermission: Bool {
        isWanted && central != nil && CBManager.authorization == .notDetermined
    }

    func isReceiving(at now: Date) -> Bool {
        guard let latest else { return false }
        return now.timeIntervalSince(latest.time) < Tuning.silentAudioAfter
    }

    /// The band can stay connected and still stop sending. Connecting again may help.
    func reconnectIfSilent() {
        guard
            let central, let band, band.state == .connected,
            Date.now.timeIntervalSince(lastSign) >= Tuning.reconnectAfter
        else { return }
        lastSign = .now
        report("Connected but silent, so connecting again")
        central.cancelPeripheralConnection(band)
    }

    /// For the recording: which band it is, and what its data looks like.
    var summary: String {
        let bytes = latestPacket.map { String(format: "%02X", $0) }.joined(separator: " ")
        return "\(bandName ?? "not connected"), data \(bytes.isEmpty ? "none" : bytes)"
    }

    private func received(_ packet: Data) {
        guard let reading = HeartRateReading(packet: packet, time: .now) else { return }
        latestPacket = packet
        lastSign = reading.time
        latest = reading
        if status != .live {
            status = .live
            problem = nil
            onEvent?(.bandSending, summary)
        }
        onReading?(reading)
    }

    private func report(_ text: String) {
        problem = text
        onEvent?(.bandProblem, text)
    }
}

// MARK: - Finding the band

extension HeartRateMonitor {
    private func stateChanged(_ state: CBManagerState) {
        switch state {
        case .poweredOn:
            connect()
        case .unknown:
            status = .searching
        default:
            // The band has to be looked up again once Bluetooth is back.
            band = nil
            searching?.cancel()
            waiting?.cancel()
            status = state == .poweredOff ? .bluetoothOff : state == .unauthorized ? .notAllowed : .searching
        }
    }

    private func connect() {
        guard isWanted, let central, central.state == .poweredOn else { return }
        status = .searching
        if let known = band ?? connectedBand() ?? savedBand() {
            use(known)
        }
        if status == .searching || status == .connecting {
            search()
        }
    }

    /// Connects to this band and to no other.
    func use(_ peripheral: CBPeripheral) {
        guard let central else { return }
        if let band, band != peripheral {
            central.cancelPeripheralConnection(band)
        }
        band = peripheral
        bandName = peripheral.name
        peripheral.delegate = self

        if peripheral.state == .connected {
            subscribe(to: peripheral)
        } else {
            status = .connecting
            // This never times out and also works in the background, so a band that drops out comes back by itself.
            central.connect(peripheral)
        }
    }

    /// Google Health normally keeps the band connected to the phone, so it's there without searching.
    private func connectedBand() -> CBPeripheral? {
        guard let central else { return nil }
        let withHeartRate = central.retrieveConnectedPeripherals(withServices: [Self.heartRateService])
        withHeartRate.forEach(noteOtherDevice)
        // Device information and battery level: most devices have them, also if iOS doesn't know about the heart rate.
        let others = central.retrieveConnectedPeripherals(withServices: [CBUUID(string: "180A"), CBUUID(string: "180F")])
        return (withHeartRate + others).first { isBand($0, name: $0.name) }
    }

    private func savedBand() -> CBPeripheral? {
        guard let id = savedID else { return nil }
        return central?.retrievePeripherals(withIdentifiers: [id]).first
    }

    private var savedID: UUID? {
        UserDefaults.standard.string(forKey: Self.savedBandKey).flatMap(UUID.init(uuidString:))
    }

    private func isBand(_ peripheral: CBPeripheral, name: String?) -> Bool {
        peripheral.identifier == savedID || name?.localizedCaseInsensitiveContains("fitbit") == true
    }

    private func noteOtherDevice(_ peripheral: CBPeripheral) {
        guard !isBand(peripheral, name: peripheral.name), !otherDevices.contains(peripheral) else { return }
        otherDevices.append(peripheral)
    }

    private func search() {
        central?.scanForPeripherals(withServices: [Self.heartRateService])
        searching?.cancel()
        searching = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard let self, !Task.isCancelled else { return }
                if let found = connectedBand(), found != band {
                    use(found)
                }
            }
        }
    }

    private func stopSearching() {
        searching?.cancel()
        otherDevices = []
        if let central, central.state == .poweredOn {
            central.stopScan()
        }
    }

    private func subscribe(to peripheral: CBPeripheral) {
        stopSearching()
        lastSign = .now
        status = .waiting
        problem = nil
        peripheral.discoverServices([Self.heartRateService])

        waiting?.cancel()
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Tuning.sharingOffAfter))
            guard let self, !Task.isCancelled, status == .waiting else { return }
            status = .silent
            // There may already be a better explanation.
            if problem == nil { report("Connected, but no heart rate arrives") }
        }
    }
}

// MARK: - Bluetooth

// The central manager uses the main queue, so all of this runs on the main actor.
extension HeartRateMonitor: CBCentralManagerDelegate {
    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let peripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        band = peripherals.first { $0.identifier == savedID } ?? peripherals.first
        band?.delegate = self
        onEvent?(.bluetooth, "Restored by iOS with \(peripherals.count) device(s)")
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let names: [CBManagerState: String] = [
            .poweredOn: "On", .poweredOff: "Off", .unauthorized: "Not allowed",
            .unsupported: "Not supported", .resetting: "Resetting", .unknown: "Unknown",
        ]
        onEvent?(.bluetooth, names[central.state] ?? "Unknown")
        stateChanged(central.state)
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let name = peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String
        if isBand(peripheral, name: name) {
            if peripheral != band { use(peripheral) }
        } else {
            noteOtherDevice(peripheral)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard isWanted, peripheral == band else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Self.savedBandKey)
        bandName = peripheral.name
        onEvent?(.bandConnected, peripheral.name ?? "No name")
        subscribe(to: peripheral)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        guard isWanted, peripheral == band else { return }
        onEvent?(.bandDisconnected, error.map(describe) ?? "")
        waiting?.cancel()
        connect()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        guard isWanted, peripheral == band else { return }
        report("Couldn't connect. \(error.map(describe) ?? "")")
        Task {
            try? await Task.sleep(for: .seconds(2))
            if status == .connecting { connect() }
        }
    }
}

extension HeartRateMonitor: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.heartRateService }) else {
            report("The band doesn't offer its heart rate. \(error.map(describe) ?? "")")
            return
        }
        peripheral.discoverCharacteristics([Self.measurement], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        guard let characteristic = service.characteristics?.first(where: { $0.uuid == Self.measurement }) else {
            report("The band's heart rate can't be read. \(error.map(describe) ?? "")")
            return
        }
        peripheral.setNotifyValue(true, for: characteristic)
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: (any Error)?
    ) {
        if let error {
            report("The band refused to send its heart rate. \(describe(error))")
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard isWanted, characteristic.uuid == Self.measurement, let packet = characteristic.value else { return }
        received(packet)
    }

    /// Happens when the band changes what it offers, for example when sharing is turned on.
    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        guard isWanted, peripheral == band else { return }
        report("The band changed what it offers, so subscribing again")
        subscribe(to: peripheral)
    }
}
