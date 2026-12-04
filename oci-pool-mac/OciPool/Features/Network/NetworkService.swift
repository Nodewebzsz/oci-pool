import Foundation

/// OCI 租户级网络管理网络服务，对接 `/api/oci/network/*`
struct NetworkService {
    let baseURL: String
    private let client = APIClient.shared

    func listParentTenants() async throws -> [TenantRegionOption] {
        let url = try client.makeURL(baseURL, path: "/tenants/listParentTenants")
        let raw = try await client.getJSON(url)
        return (try? JSONDecoder().decode([TenantRegionOption].self, from: raw)) ?? []
    }

    func getOverview(tenantId: Int64, refresh: Bool = false) async throws -> NetworkOverview {
        var query = ["tenantId": "\(tenantId)"]
        if refresh { query["refresh"] = "true" }
        let url = try client.makeURL(baseURL, path: "/api/oci/network/overview", query: query)
        let raw = try await client.getJSON(url)
        return parseOverview(try unwrapDict(raw, fallback: "查询网络总览失败"))
    }

    func getVcnDetail(tenantId: Int64, vcnId: String, compartmentId: String?, refresh: Bool = false) async throws -> NetworkVcnDetail {
        var q: [String: String] = ["tenantId": "\(tenantId)", "vcnId": vcnId]
        if let cid = compartmentId, !cid.isEmpty { q["compartmentId"] = cid }
        if refresh { q["refresh"] = "true" }
        let url = try client.makeURL(baseURL, path: "/api/oci/network/vcn-detail", query: q)
        let raw = try await client.getJSON(url)
        return parseVcnDetail(try unwrapDict(raw, fallback: "查询 VCN 详情失败"))
    }

    func createVcn(tenantId: Int64, displayName: String, cidrBlock: String, dnsLabel: String, isIpv6Enabled: Bool, quickSetup: Bool) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/network/vcn/create")
        var body: [String: Any] = [
            "tenantId": tenantId,
            "displayName": displayName,
            "cidrBlock": cidrBlock,
            "isIpv6Enabled": isIpv6Enabled,
            "quickSetup": quickSetup
        ]
        if !dnsLabel.isEmpty { body["dnsLabel"] = dnsLabel }
        try ensureSuccess(try await client.postJSON(url, body: body), fallback: "创建 VCN 失败")
    }

    func deleteVcn(tenantId: Int64, vcnId: String) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/network/vcn/delete")
        try ensureSuccess(try await client.postJSON(url, body: ["tenantId": tenantId, "vcnId": vcnId]), fallback: "删除 VCN 失败")
    }

    func createSubnet(tenantId: Int64, vcnId: String, compartmentId: String, displayName: String, cidrBlock: String, isPrivate: Bool, routeTableId: String, securityListId: String, dnsLabel: String) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/network/subnet/create")
        var body: [String: Any] = [
            "tenantId": tenantId,
            "vcnId": vcnId,
            "compartmentId": compartmentId,
            "displayName": displayName,
            "cidrBlock": cidrBlock,
            "prohibitPublicIpOnVnic": isPrivate
        ]
        if !routeTableId.isEmpty { body["routeTableId"] = routeTableId }
        if !securityListId.isEmpty { body["securityListId"] = securityListId }
        if !dnsLabel.isEmpty { body["dnsLabel"] = dnsLabel }
        try ensureSuccess(try await client.postJSON(url, body: body), fallback: "创建子网失败")
    }

    func deleteSubnet(tenantId: Int64, subnetId: String) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/network/subnet/delete")
        try ensureSuccess(try await client.postJSON(url, body: ["tenantId": tenantId, "subnetId": subnetId]), fallback: "删除子网失败")
    }

    func mutateRouteRule(tenantId: Int64, routeTableId: String, action: String, destination: String = "", networkEntityId: String = "", description: String = "", ruleIndex: Int? = nil) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/network/route-table/rules")
        var body: [String: Any] = ["tenantId": tenantId, "routeTableId": routeTableId, "action": action]
        if !destination.isEmpty { body["destination"] = destination }
        if !networkEntityId.isEmpty { body["networkEntityId"] = networkEntityId }
        if !description.isEmpty { body["description"] = description }
        if let idx = ruleIndex { body["ruleIndex"] = idx }
        try ensureSuccess(try await client.postJSON(url, body: body), fallback: "更新路由表失败")
    }

    func mutateSecurityListRule(tenantId: Int64, securityListId: String, direction: String, action: String, cidr: String = "", protocolName: String = "TCP", portMin: Int? = nil, portMax: Int? = nil, isStateless: Bool = false, description: String = "", ruleIndex: Int? = nil) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/network/security-list/rules")
        var body: [String: Any] = [
            "tenantId": tenantId,
            "securityListId": securityListId,
            "direction": direction,
            "action": action,
            "isStateless": isStateless
        ]
        if !cidr.isEmpty { body["cidr"] = cidr }
        if !protocolName.isEmpty { body["protocol"] = protocolName }
        if let pmin = portMin { body["portMin"] = pmin }
        if let pmax = portMax { body["portMax"] = pmax }
        if !description.isEmpty { body["description"] = description }
        if let idx = ruleIndex { body["ruleIndex"] = idx }
        try ensureSuccess(try await client.postJSON(url, body: body), fallback: "更新安全列表规则失败")
    }

    func mutateInternetGateway(tenantId: Int64, vcnId: String = "", compartmentId: String = "", gatewayId: String = "", action: String, displayName: String = "", isEnabled: Bool? = nil) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/network/internet-gateway/action")
        var body: [String: Any] = ["tenantId": tenantId, "action": action]
        if !vcnId.isEmpty { body["vcnId"] = vcnId }
        if !compartmentId.isEmpty { body["compartmentId"] = compartmentId }
        if !gatewayId.isEmpty { body["gatewayId"] = gatewayId }
        if !displayName.isEmpty { body["displayName"] = displayName }
        if let en = isEnabled { body["isEnabled"] = en }
        try ensureSuccess(try await client.postJSON(url, body: body), fallback: "互联网网关操作失败")
    }

    func mutateNatGateway(tenantId: Int64, vcnId: String = "", compartmentId: String = "", gatewayId: String = "", action: String, displayName: String = "") async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/network/nat-gateway/action")
        var body: [String: Any] = ["tenantId": tenantId, "action": action]
        if !vcnId.isEmpty { body["vcnId"] = vcnId }
        if !compartmentId.isEmpty { body["compartmentId"] = compartmentId }
        if !gatewayId.isEmpty { body["gatewayId"] = gatewayId }
        if !displayName.isEmpty { body["displayName"] = displayName }
        try ensureSuccess(try await client.postJSON(url, body: body), fallback: "NAT 网关操作失败")
    }

    func createPublicIp(tenantId: Int64, compartmentId: String, displayName: String, privateIpId: String) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/network/public-ip/create")
        var body: [String: Any] = ["tenantId": tenantId, "compartmentId": compartmentId]
        if !displayName.isEmpty { body["displayName"] = displayName }
        if !privateIpId.isEmpty { body["privateIpId"] = privateIpId }
        try ensureSuccess(try await client.postJSON(url, body: body), fallback: "申请保留公网 IP 失败")
    }

    func updatePublicIp(tenantId: Int64, publicIpId: String, displayName: String, privateIpId: String, unassign: Bool) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/network/public-ip/update")
        var body: [String: Any] = ["tenantId": tenantId, "publicIpId": publicIpId, "unassign": unassign]
        if !displayName.isEmpty { body["displayName"] = displayName }
        if !unassign && !privateIpId.isEmpty { body["privateIpId"] = privateIpId }
        try ensureSuccess(try await client.postJSON(url, body: body), fallback: "更新保留公网 IP 失败")
    }

    func deletePublicIp(tenantId: Int64, publicIpId: String) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/network/public-ip/delete")
        try ensureSuccess(try await client.postJSON(url, body: ["tenantId": tenantId, "publicIpId": publicIpId]), fallback: "释放保留公网 IP 失败")
    }

    // MARK: - JSON 解析

    private func unwrapDict(_ raw: Data, fallback: String) throws -> [String: Any] {
        guard let obj = try JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
            throw APIError.serverMessage(fallback)
        }
        if let ok = obj["success"] as? Bool, !ok {
            let msg = str(obj["message"]).isEmpty ? str(obj["msg"]) : str(obj["message"])
            throw APIError.serverMessage(msg.isEmpty ? fallback : msg)
        }
        return (obj["data"] as? [String: Any]) ?? obj
    }

    private func ensureSuccess(_ raw: Data, fallback: String) throws {
        guard let obj = try JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
            throw APIError.serverMessage(fallback)
        }
        if let ok = obj["success"] as? Bool, !ok {
            let msg = str(obj["message"]).isEmpty ? str(obj["msg"]) : str(obj["message"])
            throw APIError.serverMessage(msg.isEmpty ? fallback : msg)
        }
    }

    private func parseOverview(_ d: [String: Any]) -> NetworkOverview {
        let s = d["summary"] as? [String: Any] ?? [:]
        let summary = NetworkSummary(
            vcnCount: intVal(s["vcnCount"]),
            subnetCount: intVal(s["subnetCount"]),
            routeTableCount: intVal(s["routeTableCount"]),
            securityListCount: intVal(s["securityListCount"]),
            internetGatewayCount: intVal(s["internetGatewayCount"]),
            natGatewayCount: intVal(s["natGatewayCount"]),
            serviceGatewayCount: intVal(s["serviceGatewayCount"]),
            gatewayCount: intVal(s["gatewayCount"]),
            nsgCount: intVal(s["nsgCount"]),
            publicIpCount: intVal(s["publicIpCount"])
        )
        let vcns = (d["vcns"] as? [[String: Any]] ?? []).map(parseVcn)
        let ips = (d["publicIps"] as? [[String: Any]] ?? []).map {
            NetworkPublicIpItem(
                id: str($0["id"]),
                displayName: str($0["displayName"]),
                ipAddress: str($0["ipAddress"]),
                lifetime: str($0["lifetime"]),
                lifecycleState: str($0["lifecycleState"]),
                assignedEntityType: str($0["assignedEntityType"]),
                assignedEntityId: str($0["assignedEntityId"]),
                timeCreated: str($0["timeCreated"])
            )
        }
        return NetworkOverview(
            tenantId: str(d["tenantId"]),
            tenancyName: str(d["tenancyName"]),
            region: str(d["region"]),
            rootCompartmentId: str(d["rootCompartmentId"]),
            canManage: d["canManage"] as? Bool ?? true,
            summary: summary,
            vcns: vcns,
            publicIps: ips
        )
    }

    private func parseVcn(_ d: [String: Any]) -> NetworkVcnItem {
        NetworkVcnItem(
            id: str(d["id"]),
            displayName: str(d["displayName"]),
            compartmentId: str(d["compartmentId"]),
            cidrBlock: str(d["cidrBlock"]),
            cidrBlocks: (d["cidrBlocks"] as? [String]) ?? [],
            vcnDomainName: str(d["vcnDomainName"]),
            defaultRouteTableId: str(d["defaultRouteTableId"]),
            defaultSecurityListId: str(d["defaultSecurityListId"]),
            lifecycleState: str(d["lifecycleState"]),
            timeCreated: str(d["timeCreated"]),
            subnetCount: intVal(d["subnetCount"]),
            routeTableCount: intVal(d["routeTableCount"]),
            securityListCount: intVal(d["securityListCount"]),
            gatewayCount: intVal(d["gatewayCount"])
        )
    }

    private func parseVcnDetail(_ d: [String: Any]) -> NetworkVcnDetail {
        let vcn = parseVcn(d["vcn"] as? [String: Any] ?? [:])
        let subnets = (d["subnets"] as? [[String: Any]] ?? []).map {
            NetworkSubnetItem(
                id: str($0["id"]),
                displayName: str($0["displayName"]),
                cidrBlock: str($0["cidrBlock"]),
                accessType: str($0["accessType"]),
                routeTableName: str($0["routeTableName"]),
                securityListNames: ($0["securityListNames"] as? [String]) ?? [],
                subnetDomainName: str($0["subnetDomainName"]),
                lifecycleState: str($0["lifecycleState"])
            )
        }
        let rts = (d["routeTables"] as? [[String: Any]] ?? []).map { rt in
            NetworkRouteTableItem(
                id: str(rt["id"]),
                displayName: str(rt["displayName"]),
                isDefault: boolVal(rt["isDefault"]),
                routeRules: (rt["routeRules"] as? [[String: Any]] ?? []).map {
                    NetworkRouteRuleItem(
                        index: intVal($0["index"]),
                        destination: str($0["destination"]),
                        networkEntityId: str($0["networkEntityId"]),
                        networkEntityType: str($0["networkEntityType"]),
                        networkEntityName: str($0["networkEntityName"]),
                        description: str($0["description"])
                    )
                }
            )
        }
        let sls = (d["securityLists"] as? [[String: Any]] ?? []).map { sl in
            NetworkSecurityListItem(
                id: str(sl["id"]),
                displayName: str(sl["displayName"]),
                isDefault: boolVal(sl["isDefault"]),
                ingressRules: (sl["ingressSecurityRules"] as? [[String: Any]] ?? []).map {
                    NetworkSecurityRuleItem(
                        index: intVal($0["index"]),
                        cidr: str($0["source"]),
                        protocolLabel: str($0["protocolLabel"]),
                        portRange: str($0["portRange"]),
                        isStateless: boolVal($0["isStateless"]),
                        description: str($0["description"])
                    )
                },
                egressRules: (sl["egressSecurityRules"] as? [[String: Any]] ?? []).map {
                    NetworkSecurityRuleItem(
                        index: intVal($0["index"]),
                        cidr: str($0["destination"]),
                        protocolLabel: str($0["protocolLabel"]),
                        portRange: str($0["portRange"]),
                        isStateless: boolVal($0["isStateless"]),
                        description: str($0["description"])
                    )
                }
            )
        }
        let igws = (d["internetGateways"] as? [[String: Any]] ?? []).map {
            NetworkIgwItem(id: str($0["id"]), displayName: str($0["displayName"]), isEnabled: boolVal($0["isEnabled"]), lifecycleState: str($0["lifecycleState"]))
        }
        let nats = (d["natGateways"] as? [[String: Any]] ?? []).map {
            NetworkNatItem(id: str($0["id"]), displayName: str($0["displayName"]), natIp: str($0["natIp"]), lifecycleState: str($0["lifecycleState"]))
        }
        let sgws = (d["serviceGateways"] as? [[String: Any]] ?? []).map {
            NetworkSgwItem(id: str($0["id"]), displayName: str($0["displayName"]), services: ($0["services"] as? [String]) ?? [])
        }
        let nsgs = (d["nsgs"] as? [[String: Any]] ?? []).map {
            NetworkNsgItem(id: str($0["id"]), displayName: str($0["displayName"]), ruleCount: intVal($0["ruleCount"]))
        }
        let dhcps = (d["dhcpOptions"] as? [[String: Any]] ?? []).map {
            NetworkDhcpItem(id: str($0["id"]), displayName: str($0["displayName"]), isDefault: boolVal($0["isDefault"]), options: ($0["options"] as? [String]) ?? [])
        }
        return NetworkVcnDetail(
            canManage: d["canManage"] as? Bool ?? true,
            vcn: vcn,
            subnets: subnets,
            routeTables: rts,
            securityLists: sls,
            internetGateways: igws,
            natGateways: nats,
            serviceGateways: sgws,
            nsgs: nsgs,
            dhcpOptions: dhcps
        )
    }

    private func str(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }
    private func intVal(_ v: Any?) -> Int {
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String, let i = Int(s) { return i }
        return 0
    }
    private func boolVal(_ v: Any?) -> Bool {
        if let b = v as? Bool { return b }
        if let n = v as? NSNumber { return n.boolValue }
        if let s = v as? String { return s.lowercased() == "true" }
        return false
    }
}
