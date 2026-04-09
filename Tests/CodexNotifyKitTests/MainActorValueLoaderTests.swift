import Foundation
import Testing
@testable import CodexNotifyKit

@Test
func appliesLoadedValuesOnMainActor() async throws {
    let state = MainActorValueLoader.State<Int>()

    MainActorValueLoader.load(
        operation: {
            await Task.yield()
            return 42
        },
        state: state
    )

    let result = await state.awaitValue()
    #expect(result.value == 42)
    #expect(result.wasMainActor)
}
