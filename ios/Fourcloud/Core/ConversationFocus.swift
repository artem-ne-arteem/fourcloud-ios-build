import Foundation

struct ConversationFocus {
    struct Ticket: Equatable {
        let id: String?
        let selection: UInt
        let request: UInt
    }

    private(set) var id: String?
    private(set) var selection: UInt = 0
    private var request: UInt = 0

    mutating func select(_ id: String?) {
        self.id = id
        selection &+= 1
        request &+= 1
    }

    mutating func beginRequest() -> Ticket {
        request &+= 1
        return Ticket(id: id, selection: selection, request: request)
    }

    func accepts(_ ticket: Ticket, responseID: String?) -> Bool {
        isCurrent(ticket) && responseID == id
    }

    func isCurrent(_ ticket: Ticket) -> Bool {
        ticket.id == id && ticket.selection == selection && ticket.request == request
    }

    mutating func followNewConversation(_ id: String, from selection: UInt) -> Bool {
        guard self.selection == selection else { return false }
        select(id)
        return true
    }
}
