extension BookModel {
    func node(id: String) -> ContentModel? {
        func find(_ nodes: [ContentModel]) -> ContentModel? {
            for node in nodes {
                if node.id == id { return node }
                if let children = node.contents, let match = find(children) { return match }
            }
            return nil
        }
        return find(content)
    }
}
