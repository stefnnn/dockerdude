import Foundation

class UnixSocketClient {
    private let socketPath: String
    
    init(socketPath: String) {
        self.socketPath = socketPath
    }
    
    func request(method: String, path: String, completion: @escaping (Data?, Error?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            do {
                let body = try performRequest(method: method, path: path)
                DispatchQueue.main.async {
                    completion(body, nil)
                }
            } catch {
                DispatchQueue.main.async {
                    completion(nil, error)
                }
            }
        }
    }
    
    private func performRequest(method: String, path: String) throws -> Data {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw SocketError.socketCreation(errno)
        }
        defer { close(fd) }
        
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        
        let pathBytes = socketPath.utf8CString
        guard pathBytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else {
            throw SocketError.pathTooLong
        }
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            let raw = UnsafeMutableRawPointer(ptr)
            pathBytes.withUnsafeBufferPointer { buf in
                raw.copyMemory(from: buf.baseAddress!, byteCount: buf.count)
            }
        }
        
        let addrSize = MemoryLayout<sockaddr_un>.size
        let connectResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPtr in
                connect(fd, sockaddrPtr, socklen_t(addrSize))
            }
        }
        guard connectResult == 0 else {
            throw SocketError.connectFailed(errno)
        }
        
        let httpRequest = "\(method) \(path) HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"
        guard let requestData = httpRequest.data(using: .utf8) else {
            throw SocketError.encodingFailed
        }
        
        let sent = requestData.withUnsafeBytes { buf in
            write(fd, buf.baseAddress!, buf.count)
        }
        guard sent == requestData.count else {
            throw SocketError.writeFailed(errno)
        }
        
        var responseData = Data()
        let bufferSize = 65536
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }
        
        while true {
            let bytesRead = read(fd, buffer, bufferSize)
            if bytesRead > 0 {
                responseData.append(buffer, count: bytesRead)
            } else if bytesRead == 0 {
                break
            } else {
                throw SocketError.readFailed(errno)
            }
        }
        
        return try parseHTTPBody(from: responseData)
    }
    
    private func parseHTTPBody(from data: Data) throws -> Data {
        guard let headerEnd = findHeaderEnd(in: data) else {
            throw SocketError.invalidResponse
        }
        
        let headerData = data[data.startIndex..<headerEnd]
        guard let headerString = String(data: headerData, encoding: .utf8) else {
            throw SocketError.invalidResponse
        }
        
        let headerLines = headerString.components(separatedBy: "\r\n")
        var headers: [String: String] = [:]
        for line in headerLines.dropFirst() {
            let parts = line.split(separator: ":", maxSplits: 1)
            if parts.count == 2 {
                headers[parts[0].lowercased().trimmingCharacters(in: .whitespaces)] =
                    parts[1].trimmingCharacters(in: .whitespaces)
            }
        }
        
        let bodyStart = headerEnd + 4
        
        if let transferEncoding = headers["transfer-encoding"],
           transferEncoding.lowercased().contains("chunked") {
            return try decodeChunkedBody(from: data[bodyStart...])
        }
        
        return Data(data[bodyStart...])
    }
    
    private func findHeaderEnd(in data: Data) -> Data.Index? {
        guard data.count >= 4 else { return nil }
        for i in data.startIndex..<(data.endIndex - 3) {
            if data[i] == 0x0D && data[i+1] == 0x0A && data[i+2] == 0x0D && data[i+3] == 0x0A {
                return i
            }
        }
        return nil
    }
    
    private func decodeChunkedBody(from data: Data) throws -> Data {
        var result = Data()
        var position = data.startIndex
        
        while position < data.endIndex {
            guard let lineEnd = findCRLF(in: data, from: position) else { break }
            
            let sizeData = data[position..<lineEnd]
            guard let sizeString = String(data: sizeData, encoding: .utf8),
                  let chunkSize = Int(sizeString.trimmingCharacters(in: .whitespaces), radix: 16) else {
                break
            }
            
            if chunkSize == 0 { break }
            
            let chunkStart = lineEnd + 2
            let chunkEnd = min(chunkStart + chunkSize, data.endIndex)
            result.append(data[chunkStart..<chunkEnd])
            
            position = chunkEnd + 2
        }
        
        return result
    }
    
    private func findCRLF(in data: Data, from start: Data.Index) -> Data.Index? {
        guard start < data.endIndex - 1 else { return nil }
        for i in start..<(data.endIndex - 1) {
            if data[i] == 0x0D && data[i+1] == 0x0A {
                return i
            }
        }
        return nil
    }
    
    enum SocketError: LocalizedError {
        case socketCreation(Int32)
        case pathTooLong
        case connectFailed(Int32)
        case encodingFailed
        case writeFailed(Int32)
        case readFailed(Int32)
        case invalidResponse
        
        var errorDescription: String? {
            switch self {
            case .socketCreation(let code): return "Socket creation failed: \(code)"
            case .pathTooLong: return "Socket path too long"
            case .connectFailed(let code): return "Connect failed: \(code)"
            case .encodingFailed: return "Encoding failed"
            case .writeFailed(let code): return "Write failed: \(code)"
            case .readFailed(let code): return "Read failed: \(code)"
            case .invalidResponse: return "Invalid HTTP response"
            }
        }
    }
}
