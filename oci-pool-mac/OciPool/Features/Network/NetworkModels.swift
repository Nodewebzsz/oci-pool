import Foundation

enum NetworkOverviewTab: String, CaseIterable, Identifiable {
    case vcns
    case publicIps

    var id: String { rawValue }
    var title: String { self == .vcns ? "虚拟云网络 (VCN)" : "保留公网 IP" }
}

enum NetworkVcnDetailTab: String, CaseIterable, Identifiable {
    case subnets
    case routeTables
    case securityLists
    case gateways
    case nsgDhcp

    var id: String { rawValue }
    var title: String {
        switch self {
        case .subnets: return "子网"
        case .routeTables: return "路由表"
        case .securityLists: return "安全列表"
        case .gateways: return "网关"
        case .nsgDhcp: return "NSG & DHCP"
        }
    }
}

struct NetworkSummary: Equatable {
    var vcnCount: Int = 0
    var subnetCount: Int = 0
    var routeTableCount: Int = 0
    var securityListCount: Int = 0
    var internetGatewayCount: Int = 0
    var natGatewayCount: Int = 0
    var serviceGatewayCount: Int = 0
    var gatewayCount: Int = 0
    var nsgCount: Int = 0
    var publicIpCount: Int = 0
}

struct NetworkVcnItem: Identifiable, Equatable {
    var id: String
    var displayName: String
    var compartmentId: String
    var cidrBlock: String
    var cidrBlocks: [String]
    var vcnDomainName: String
    var defaultRouteTableId: String
    var defaultSecurityListId: String
    var lifecycleState: String
    var timeCreated: String
    var subnetCount: Int
    var routeTableCount: Int
    var securityListCount: Int
    var gatewayCount: Int
}

struct NetworkPublicIpItem: Identifiable, Equatable {
    var id: String
    var displayName: String
    var ipAddress: String
    var lifetime: String
    var lifecycleState: String
    var assignedEntityType: String
    var assignedEntityId: String
    var timeCreated: String
}

struct NetworkOverview: Equatable {
    var tenantId: String
    var tenancyName: String
    var region: String
    var rootCompartmentId: String
    var canManage: Bool
    var summary: NetworkSummary
    var vcns: [NetworkVcnItem]
    var publicIps: [NetworkPublicIpItem]
}

struct NetworkSubnetItem: Identifiable, Equatable {
    var id: String
    var displayName: String
    var cidrBlock: String
    var accessType: String
    var routeTableName: String
    var securityListNames: [String]
    var subnetDomainName: String
    var lifecycleState: String
}

struct NetworkRouteRuleItem: Identifiable, Equatable {
    var id: String { "\(index)-\(destination)-\(networkEntityId)" }
    var index: Int
    var destination: String
    var networkEntityId: String
    var networkEntityType: String
    var networkEntityName: String
    var description: String
}

struct NetworkRouteTableItem: Identifiable, Equatable {
    var id: String
    var displayName: String
    var isDefault: Bool
    var routeRules: [NetworkRouteRuleItem]
}

struct NetworkSecurityRuleItem: Identifiable, Equatable {
    var id: String { "\(index)-\(protocolLabel)-\(portRange)-\(cidr)" }
    var index: Int
    var cidr: String
    var protocolLabel: String
    var portRange: String
    var isStateless: Bool
    var description: String
}

struct NetworkSecurityListItem: Identifiable, Equatable {
    var id: String
    var displayName: String
    var isDefault: Bool
    var ingressRules: [NetworkSecurityRuleItem]
    var egressRules: [NetworkSecurityRuleItem]
}

struct NetworkIgwItem: Identifiable, Equatable {
    var id: String
    var displayName: String
    var isEnabled: Bool
    var lifecycleState: String
}

struct NetworkNatItem: Identifiable, Equatable {
    var id: String
    var displayName: String
    var natIp: String
    var lifecycleState: String
}

struct NetworkSgwItem: Identifiable, Equatable {
    var id: String
    var displayName: String
    var services: [String]
}

struct NetworkNsgItem: Identifiable, Equatable {
    var id: String
    var displayName: String
    var ruleCount: Int
}

struct NetworkDhcpItem: Identifiable, Equatable {
    var id: String
    var displayName: String
    var isDefault: Bool
    var options: [String]
}

struct NetworkVcnDetail: Equatable {
    var canManage: Bool
    var vcn: NetworkVcnItem
    var subnets: [NetworkSubnetItem]
    var routeTables: [NetworkRouteTableItem]
    var securityLists: [NetworkSecurityListItem]
    var internetGateways: [NetworkIgwItem]
    var natGateways: [NetworkNatItem]
    var serviceGateways: [NetworkSgwItem]
    var nsgs: [NetworkNsgItem]
    var dhcpOptions: [NetworkDhcpItem]
}

enum NetworkSheet: Identifiable {
    case createVcn
    case createPublicIp
    case editPublicIp
    case createSubnet
    case addRouteRule
    case addSecurityRule(direction: String)
    case createGateway(isIgw: Bool)

    var id: String {
        switch self {
        case .createVcn: return "createVcn"
        case .createPublicIp: return "createPublicIp"
        case .editPublicIp: return "editPublicIp"
        case .createSubnet: return "createSubnet"
        case .addRouteRule: return "addRouteRule"
        case .addSecurityRule(let d): return "addSecurityRule-\(d)"
        case .createGateway(let igw): return "createGateway-\(igw)"
        }
    }
}
