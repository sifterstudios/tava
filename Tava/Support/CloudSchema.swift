#if DEBUG
import CoreData
import SwiftData

/// Registers every record type and field with iCloud's development environment.
///
/// iCloud otherwise learns a field only when a record with a value for it is saved, so
/// fields that happen to be empty would be missing when the layout is deployed to
/// production. Run a debug build once with the launch argument `-initCloudKitSchema`, on a
/// device or simulator signed in to iCloud, after any change to the models. Then deploy the
/// schema to production in the CloudKit Console.
enum CloudSchema {
    static let containerIdentifier = "iCloud.no.sifterstudios.tava"

    static func initialize() {
        do {
            let configuration = ModelConfiguration(schema: AppContainer.schema)
            let description = NSPersistentStoreDescription(url: configuration.url)
            description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(
                containerIdentifier: containerIdentifier)
            description.shouldAddStoreAsynchronously = false

            guard let model = NSManagedObjectModel.makeManagedObjectModel(
                for: [Exercise.self, PracticeSession.self, PracticeEntry.self, DayLog.self])
            else {
                print("CloudSchema: could not build the model")
                return
            }
            let container = NSPersistentCloudKitContainer(name: "Tava", managedObjectModel: model)
            container.persistentStoreDescriptions = [description]
            var loadError: Error?
            container.loadPersistentStores { _, error in loadError = error }
            if let loadError { throw loadError }

            try container.initializeCloudKitSchema()

            // Release the file so SwiftData can open it.
            if let store = container.persistentStoreCoordinator.persistentStores.first {
                try container.persistentStoreCoordinator.remove(store)
            }
            print("CloudSchema: initialized")
        } catch {
            print("CloudSchema: failed: \(error)")
        }
    }
}
#endif
