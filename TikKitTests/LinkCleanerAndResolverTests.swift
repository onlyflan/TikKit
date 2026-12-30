import XCTest
@testable import TikKit

final class LinkCleanerAndResolverTests: XCTestCase {
    func testDetectPlatforms() throws {
        XCTAssertEqual(TikTokLinkCleaner.detectPlatform(for: try XCTUnwrap(URL(string: "https://vt.tiktok.com/abc/"))), .tiktok)
        XCTAssertEqual(TikTokLinkCleaner.detectPlatform(for: try XCTUnwrap(URL(string: "https://v.douyin.com/xyz/"))), .tiktok)
        XCTAssertEqual(TikTokLinkCleaner.detectPlatform(for: try XCTUnwrap(URL(string: "https://www.instagram.com/reel/123/?igsh=abc"))), .instagram)
        XCTAssertEqual(TikTokLinkCleaner.detectPlatform(for: try XCTUnwrap(URL(string: "https://youtu.be/dQw4w9WgXcQ?si=track"))), .youtube)
        XCTAssertEqual(TikTokLinkCleaner.detectPlatform(for: try XCTUnwrap(URL(string: "https://x.com/user/status/999?s=20&t=abc"))), .twitterX)
        XCTAssertEqual(TikTokLinkCleaner.detectPlatform(for: try XCTUnwrap(URL(string: "https://www.threads.net/@user/post/123"))), .threads)
        XCTAssertEqual(TikTokLinkCleaner.detectPlatform(for: try XCTUnwrap(URL(string: "https://www.facebook.com/reel/456/?fbclid=xyz"))), .facebook)
        XCTAssertEqual(TikTokLinkCleaner.detectPlatform(for: try XCTUnwrap(URL(string: "https://example.com/article?id=42&utm_source=x"))), .generic)
    }

    func testStripTrackingPerPlatform() throws {
        // YouTube keeps v and t, strips si and feature
        let yt = try XCTUnwrap(URL(string: "https://www.youtube.com/watch?v=abc123&t=45s&si=secret&feature=share"))
        let (ytClean, ytRemoved) = TikTokLinkCleaner.stripTrackingParameters(from: yt, platform: .youtube)
        XCTAssertEqual(ytRemoved, 2)
        XCTAssertTrue(ytClean.absoluteString.contains("v=abc123"))
        XCTAssertTrue(ytClean.absoluteString.contains("t=45s"))
        XCTAssertFalse(ytClean.absoluteString.contains("si="))
        XCTAssertFalse(ytClean.absoluteString.contains("feature="))

        // Instagram strips igsh
        let ig = try XCTUnwrap(URL(string: "https://www.instagram.com/reel/C12345/?igsh=tracking123&utm_source=ig_web"))
        let (igClean, igRemoved) = TikTokLinkCleaner.stripTrackingParameters(from: ig, platform: .instagram)
        XCTAssertEqual(igRemoved, 2)
        XCTAssertEqual(igClean.absoluteString, "https://www.instagram.com/reel/C12345")

        // X strips s and t
        let xURL = try XCTUnwrap(URL(string: "https://x.com/onlyflan/status/123456?s=46&t=abcdef"))
        let (xClean, xRemoved) = TikTokLinkCleaner.stripTrackingParameters(from: xURL, platform: .twitterX)
        XCTAssertEqual(xRemoved, 2)
        XCTAssertEqual(xClean.absoluteString, "https://x.com/onlyflan/status/123456")

        // Generic keeps non-tracking id, strips utm_source and fbclid
        let generic = try XCTUnwrap(URL(string: "https://example.com/post?id=77&utm_source=fb&fbclid=xyz"))
        let (genClean, genRemoved) = TikTokLinkCleaner.stripTrackingParameters(from: generic, platform: .generic)
        XCTAssertEqual(genRemoved, 2)
        XCTAssertEqual(genClean.absoluteString, "https://example.com/post?id=77")
    }

    func testCleanLinkResultBackwardCompatibleDecoding() throws {
        let legacyJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "originalURL": "https://vt.tiktok.com/ZSN123/",
          "cleanURL": "https://www.tiktok.com/@creator/video/7123456789",
          "videoID": "7123456789",
          "removedParamsCount": 5,
          "createdAt": 0
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(CleanLinkResult.self, from: legacyJSON)
        XCTAssertEqual(decoded.platform, .tiktok)
        XCTAssertEqual(decoded.videoID, "7123456789")
    }

    func testTikWMVideoAndSlideshowParsing() throws {
        let videoJSON = """
        {
          "code": 0,
          "msg": "success",
          "data": {
            "title": "Demo clip",
            "duration": 14,
            "play": "http://www.tikwm.com/video/sd.mp4",
            "hdplay": "http://www.tikwm.com/video/hd.mp4",
            "music_info": { "title": "Sound", "author": "DJ", "play": "/music/sound.mp3" },
            "author": { "nickname": "Creator", "unique_id": "creator" }
          }
        }
        """.data(using: .utf8)!

        let media = try TikTokVideoResolver.parseTikWMResponse(
            data: videoJSON,
            cleanURL: "https://www.tiktok.com/@creator/video/1",
            preferHD: true
        )
        XCTAssertEqual(media.videoDownloadURL?.absoluteString, "https://www.tikwm.com/video/hd.mp4")
        XCTAssertEqual(media.musicDownloadURL?.absoluteString, "https://www.tikwm.com/music/sound.mp3")
        XCTAssertFalse(media.isPhotoSlideshow)

        let slideJSON = """
        {
          "code": 0,
          "data": {
            "title": "Slide Post",
            "play": "https://www.tikwm.com/music/bg.mp3",
            "images": ["https://www.tikwm.com/img1.jpg", "https://www.tikwm.com/img2.jpg"],
            "author": { "unique_id": "slider" }
          }
        }
        """.data(using: .utf8)!

        let slide = try TikTokVideoResolver.parseTikWMResponse(
            data: slideJSON,
            cleanURL: "https://www.tiktok.com/@slider/photo/2",
            preferHD: true
        )
        XCTAssertTrue(slide.isPhotoSlideshow)
        XCTAssertNil(slide.videoDownloadURL)
        XCTAssertEqual(slide.imageURLs.count, 2)
    }

    func testCobaltV10Parsing() throws {
        let tunnelJSON = """
        {
          "status": "tunnel",
          "url": "https://cobalt.example.com/tunnel/abc",
          "audio": "https://cobalt.example.com/audio/abc",
          "filename": "ig_reel.mp4"
        }
        """.data(using: .utf8)!

        let media = try TikTokVideoResolver.parseCobaltResponse(
            data: tunnelJSON,
            cleanURL: "https://www.instagram.com/reel/abc"
        )
        XCTAssertEqual(media.videoDownloadURL?.absoluteString, "https://cobalt.example.com/tunnel/abc")
        XCTAssertEqual(media.authorName, "Instagram")

        let pickerJSON = """
        {
          "status": "picker",
          "picker": [
            { "type": "photo", "url": "https://cdn.example.com/1.jpg" },
            { "type": "photo", "url": "https://cdn.example.com/2.jpg" }
          ]
        }
        """.data(using: .utf8)!

        let slide = try TikTokVideoResolver.parseCobaltResponse(
            data: pickerJSON,
            cleanURL: "https://www.instagram.com/p/xyz"
        )
        XCTAssertTrue(slide.isPhotoSlideshow)
        XCTAssertEqual(slide.imageURLs.count, 2)
    }
}
