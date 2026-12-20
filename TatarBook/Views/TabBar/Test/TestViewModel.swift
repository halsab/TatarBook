//
//  TestViewModel.swift
//  TatarBook
//
//  Created by halsab on 28.03.2022.
//

import SwiftUI
import Combine

class TestViewModel: ObservableObject {
    
    @Published var model: TestModel = TestModel(version: "", content: [])
    @Published var tests: [Test] = []
    @Published var selectedTests: Set<Test> = []
    @Published var currentVersion: String = ""
    @Published var isLoading = false
    @Published var needData = false
    
    #if DEBUG
    @Published private(set) var devLoadFailed = false
    #endif
    private let session: ReadingDataSession
    private var cancellabels: Set<AnyCancellable> = []
    
    init(session: ReadingDataSession) {
        self.session = session
        model = DataManager.shared.getLocalFile(type: .test, source: session.source) ?? TestModel(version: "", content: [])
        $model
            .sink { [unowned self] sinkModel in
                tests = sinkModel.content.filter { !$0.questions.isEmpty }
                selectedTests.formIntersection(tests)
                needData = sinkModel.version.isEmpty
                currentVersion = sinkModel.version
            }
            .store(in: &cancellabels)
    }
    
    func update(expectedVersion: String?, latestExpectedVersion: @escaping () -> String?) {
        guard session.isActive, !isLoading else { return }
        isLoading = true
        NetworkManager.shared.getModel(of: .test, in: session, validate: { (candidate: TestModel) in
            expectedVersion.map { candidate.version == $0 && latestExpectedVersion() == $0 } ?? true
        }) { [weak self] (model: TestModel?) in
            guard let self, self.session.isActive else { return }
            self.isLoading = false
            // A manifest refresh may supersede this request while onChange sees isLoading.
            // Retry only for the newly observed version; a failure at that version is final.
            if let expectedVersion, let latest = latestExpectedVersion(), latest != expectedVersion {
                if self.currentVersion != latest || self.needData {
                    self.update(expectedVersion: latest, latestExpectedVersion: latestExpectedVersion)
                }
                return
            }
            #if DEBUG
            self.devLoadFailed = self.session.source == .dev && model == nil
            #endif
            if let model { self.model = model }
        }
    }
}
