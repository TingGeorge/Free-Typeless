public struct ModelFile: Sendable {
    public let path: String
    public let bytes: Int
    public let sha256: String
    public static let revision = "98f452ae43451bd13c66d9a9ef697f439c5e8a61"
    public static let required: [ModelFile] = [
        .init(path: "cohere_decoder_cache_external_v4.mlmodelc/analytics/coremldata.bin", bytes: 243,
              sha256: "a41164899ccfa5303fe62d87796f4bf5df43bb415d72abc46f7b88c8b9d0cb08"),
        .init(path: "cohere_decoder_cache_external_v4.mlmodelc/coremldata.bin", bytes: 1127,
              sha256: "00c43be36ed504cc3a3b32c1e7b16e8ed41c9d8e55fdcf4a16f7def5a191cbba"),
        .init(path: "cohere_decoder_cache_external_v4.mlmodelc/metadata.json", bytes: 8703,
              sha256: "75d4b5b4eaa8b5f590ec34092cb14fbf9b48de09f726930c09ddceb14c357008"),
        .init(path: "cohere_decoder_cache_external_v4.mlmodelc/model.mil", bytes: 193766,
              sha256: "e01bc229146924fb5a8f5aa72f104dfd263ebe360189cc4a99815296ce29d386"),
        .init(path: "cohere_decoder_cache_external_v4.mlmodelc/weights/weight.bin", bytes: 167981120,
              sha256: "466109cd7329c4c821a9dcd6fe100280aa07a64c7f2882a40788243d6403417f"),
        .init(path: "cohere_encoder_v3.mlmodelc/analytics/coremldata.bin", bytes: 243,
              sha256: "c467108ec9242bedfdc18019cd433fd7af1aeaeee579b1ca7282f7cb78cc0287"),
        .init(path: "cohere_encoder_v3.mlmodelc/coremldata.bin", bytes: 758,
              sha256: "a8a91233101c67e7cf5b20651960075b78cb84ddfefe5ddcbf2ff364c1505192"),
        .init(path: "cohere_encoder_v3.mlmodelc/metadata.json", bytes: 3600,
              sha256: "35483b73da322692e7900ed793e8aa8430a89da6bc436f021fee4d32a2e4a5ab"),
        .init(path: "cohere_encoder_v3.mlmodelc/model.mil", bytes: 1276775,
              sha256: "f3e39a468d1056b3aaab655dc1d4a56fc51052c50f5ca75c647e4e72e7b1461a"),
        .init(path: "cohere_encoder_v3.mlmodelc/weights/weight.bin", bytes: 359977728,
              sha256: "6c7432dab450c7ada136c3b7efaceaac68cbddfba32c0cf664b07e79c8229475"),
        .init(path: "vocab.json", bytes: 322131,
              sha256: "43439bf10b6818ed8df748a119abd0c8bd8d4d783baf5fa470d3a16903311076"),
    ]
}
