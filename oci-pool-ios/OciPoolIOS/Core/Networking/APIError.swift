import Foundation

/// 统一网络与业务错误类型
enum APIError: Error, LocalizedError, Equatable {
    case unauthorized
    case serverMessage(String)
    case invalidURL
    case invalidResponse
    case decoding(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "会话已过期，请重新登录"
        case .serverMessage(let msg):
            return msg
        case .invalidURL:
            return "后端服务器地址无效"
        case .invalidResponse:
            return "服务器返回了无效响应"
        case .decoding(let detail):
            return "数据解析失败：\(detail)"
        case .network(let detail):
            return "网络连接异常：\(detail)"
        }
    }
}
