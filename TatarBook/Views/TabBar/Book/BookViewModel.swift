//
//  BookViewModel.swift
//  TatarBook
//
//  Created by Ha Sab on 23.03.2022.
//

import SwiftUI
import Combine

class BookViewModel: ObservableObject {
    
    @Published var model: BookModel
    @Published var contents: [ContentModel] = []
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
        model = DataManager.shared.getLocalFile(type: .book, source: session.source) ?? BookModel(version: "", content: [])
        $model
            .sink { [unowned self] sinkModel in
                contents = sinkModel.content
                needData = contents.isEmpty
                currentVersion = sinkModel.version
            }
            .store(in: &cancellabels)
    }
    
    func update(expectedVersion: String?, latestExpectedVersion: @escaping () -> String?) {
        guard session.isActive, !isLoading else { return }
        isLoading = true
        NetworkManager.shared.getModel(of: .book, in: session, validate: { (candidate: BookModel) in
            expectedVersion.map { candidate.version == $0 && latestExpectedVersion() == $0 } ?? true
        }) { [weak self] (model: BookModel?) in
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
