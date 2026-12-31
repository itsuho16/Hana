import Foundation
import Testing

@testable import Hana

/// 跟进 Han1meViewer 记录的站点改版。HTML 片段按上游提交里的测试样例去标识化。
@MainActor
@Suite("Site markup compatibility")
struct HanimeSiteCompatTests {
  private let parser = HanimeHTMLParser(baseURL: URL(string: "https://example.invalid/")!)

  // MARK: - Video sources (Han1meViewer 7d202f1f)

  @Test("video sources read data-src, fall back to src, and prefer data-src")
  func videoSourceAttributes() throws {
    let video = try parseVideo(
      sources: """
        <source data-src="https://media.example.invalid/1-1080p.mp4?secure=a" type="video/mp4" size="1080">
        <source src="https://media.example.invalid/1-720p.mp4?secure=b" type="video/mp4" size="720">
        <source src="https://media.example.invalid/placeholder.mp4" data-src="https://media.example.invalid/1-480p.mp4?secure=c" type="video/mp4" size="480">
        <source src="" type="video/mp4" size="240">
        """)

    #expect(video.resolutions.map(\.quality) == ["1080P", "720P", "480P"])
    #expect(
      video.resolutions.map(\.url.absoluteString) == [
        "https://media.example.invalid/1-1080p.mp4?secure=a",
        "https://media.example.invalid/1-720p.mp4?secure=b",
        "https://media.example.invalid/1-480p.mp4?secure=c",
      ])
  }

  // MARK: - Comments (Han1meViewer 033f2f30)

  @Test("each comment-item-block is one comment with its own id")
  func commentBlocks() throws {
    let blocks = (0..<5).map { commentBlock(id: String(644_270 + $0), index: $0) }.joined()
    let page = try parser.parseComments(
      commentsJSON(
        """
        <input name="_token" value="token">
        <input name="comment-user-id" value="42">
        <div id="comment-start">\(blocks)</div>
        <div id="comment-scroll-sentinel" data-has-more="1" data-next-offset="100"></div>
        """))

    #expect(page.comments.count == 5)
    #expect(page.comments.map(\.commentID) == ["644270", "644271", "644272", "644273", "644274"])
    #expect(page.comments.map(\.content) == (0..<5).map { "评论内容\($0)" })
    #expect(page.comments.map(\.post.foreignID) == ["644270", "644271", "644272", "644273", "644274"])
    #expect(page.comments.map(\.thumbUp) == [0, 1, 2, 3, 4])
    #expect(page.comments[1].replyCount == 3)
    #expect(page.currentUserID == "42")
    #expect(page.csrfToken == "token")
    #expect(page.nextOffset == 100)
  }

  @Test("the last batch has no next offset")
  func commentSentinelWithoutMore() throws {
    let page = try parser.parseComments(
      commentsJSON(
        """
        <div id="comment-start">\(commentBlock(id: "1", index: 0))</div>
        <div id="comment-scroll-sentinel" data-has-more="0" data-next-offset="1"></div>
        """))

    #expect(page.comments.count == 1)
    #expect(page.nextOffset == nil)
  }

  @Test("legacy comments still group four sibling nodes")
  func legacyCommentGroups() throws {
    let legacy = (0..<2).map { index in
      """
      <div><img src="https://media.example.invalid/a\(index).jpg"></div>
      <div>
        <div class="comment-index-text"><a href="/user/1">旧用户\(index)</a><span>1天前</span></div>
        <div class="comment-index-text">旧评论\(index)</div>
      </div>
      <div id="comment-like-form-wrapper"><span style="x">thumb_up</span><span style="x">\(index)</span></div>
      <div id="reply-section-wrapper-\(500 + index)"></div>
      """
    }.joined()
    let page = try parser.parseComments(commentsJSON("<div id=\"comment-start\">\(legacy)</div>"))

    #expect(page.comments.map(\.content) == ["旧评论0", "旧评论1"])
    #expect(page.comments.map(\.commentID) == ["500", "501"])
    #expect(page.nextOffset == nil)
  }

  @Test("later batches parse items_html and merge without duplicates")
  func moreComments() throws {
    let html = commentBlock(id: "2", index: 2) + commentBlock(id: "3", index: 3)
    let json = try jsonString(["items_html": html, "has_more": true, "next_offset": 200])
    let next = try parser.parseMoreComments(json)
    #expect(next.comments.map(\.commentID) == ["2", "3"])
    #expect(next.nextOffset == 200)

    let first = try parser.parseComments(
      commentsJSON(
        """
        <div id="comment-start">\(commentBlock(id: "1", index: 1))\(commentBlock(id: "2", index: 2))</div>
        <div id="comment-scroll-sentinel" data-has-more="1" data-next-offset="100"></div>
        """))
    let merged = first.appending(next)
    #expect(merged.comments.map(\.commentID) == ["1", "2", "3"])
    #expect(merged.nextOffset == 200)

    let stringOffset = try parser.parseMoreComments(
      jsonString(["items_html": html, "has_more": true, "next_offset": "300"]))
    #expect(stringOffset.nextOffset == 300)
    let missingHTML = try parser.parseMoreComments(jsonString(["has_more": true, "next_offset": 300]))
    #expect(missingHTML.comments.isEmpty)

    let lastJSON = try jsonString(["items_html": html, "has_more": true, "next_offset": 300])
    let repeated = merged.appending(try parser.parseMoreComments(lastJSON))
    #expect(repeated.comments.count == 3)
    #expect(repeated.nextOffset == nil, "a batch with nothing new stops pagination")
  }

  // MARK: - Replies (Han1meViewer 86fc4f9c)

  @Test("each data-reply-id node is one reply")
  func singleNodeReplies() throws {
    let replies = (0..<7).map { index in
      let id = String(304_516 + index)
      return """
        <div data-reply-id="\(id)">
          <div class="report-btn-wrapper">
            <a href="/user/1"><img class="img-circle" src="https://media.example.invalid/avatar-\(index).jpg"></a>
            <div class="comment-index-text"><a href="/user/1">用户\(index)</a><span style="color:gray">3小時前</span></div>
            <div class="comment-index-text">回复内容\(index)</div>
            <span class="report-btn report-reply-btn" data-reportable-id="\(id)" data-reportable-type="reply">more_vert</span>
          </div>
          <div style="padding-left:45px">
            <span class="material-icons-outlined" style="font-size:1.12em">thumb_up</span>
            <span style="font-size:0.90em">\(index)</span>
            <span class="material-icons-outlined" style="font-size:1.12em">thumb_down</span>
          </div>
        </div>
        """
    }.joined()
    let json = try jsonString(["comment_id": "644273", "replies": "<div id=\"reply-start-644273\">\(replies)</div>"])
    let page = try parser.parseCommentReplies(json)

    #expect(page.comments.count == 7)
    #expect(page.comments.map(\.commentID) == (0..<7).map { String(304_516 + $0) })
    #expect(page.comments.map(\.content) == (0..<7).map { "回复内容\($0)" })
    #expect(page.comments.map(\.thumbUp) == Array(0..<7))
    #expect(page.comments.allSatisfy { $0.isChildComment })
  }

  @Test("logged-in replies read the like form inside the same node")
  func singleNodeReplyLikeForm() throws {
    let html = """
      <div id="reply-start-1"><div data-reply-id="304516">
        <img class="img-circle" src="https://media.example.invalid/avatar.jpg">
        <div class="comment-index-text"><a href="/user/1">示例用户</a><span>3小時前</span></div>
        <div class="comment-index-text">回复正文</div>
        <form class="comment-like-form">
          <span>thumb_up</span><span>4</span>
          <input id="foreign_id" name="foreign_id" value="304516">
          <input id="is_positive" name="is_positive" value="1">
          <input name="comment-likes-count" value="9">
          <input name="comment-likes-sum" value="10">
          <input name="like-comment-status" value="1">
          <input name="unlike-comment-status" value="0">
        </form>
      </div></div>
      """
    let reply = try #require(try parser.parseCommentReplies(jsonString(["replies": html])).comments.first)

    #expect(reply.commentID == "304516")
    #expect(reply.post.foreignID == "304516")
    #expect(reply.thumbUp == 9)
    #expect(reply.isLiked)
    #expect(!reply.isDisliked)
  }

  @Test("legacy paired replies remain supported")
  func legacyReplyPairs() throws {
    func pair(_ id: String) -> String {
      """
      <div class="reply-basic">
        <a href="/user/1"><img class="img-circle" src="https://media.example.invalid/avatar.jpg"></a>
        <div class="comment-index-text"><a href="/user/1">旧用户</a><span>1天前</span></div>
        <div class="comment-index-text">旧格式回复\(id)</div>
      </div>
      <div class="reply-like-form">
        <input id="foreign_id" name="foreign_id" value="\(id)">
        <input name="comment-likes-count" value="2">
      </div>
      """
    }
    let html = "<div id=\"reply-start-1\">\(pair("11"))\(pair("12"))</div>"
    let page = try parser.parseCommentReplies(jsonString(["replies": html]))

    #expect(page.comments.map(\.content) == ["旧格式回复11", "旧格式回复12"])
    #expect(page.comments.map(\.post.foreignID) == ["11", "12"])
    #expect(page.comments.map(\.thumbUp) == [2, 2])
  }

  // MARK: - Card subtitles (Han1meViewer aa83132b, 58a3d7f8)

  @Test(
    "card subtitles keep artist and upload time in old and new markup",
    arguments: [
      #"<div class="subtitle"><a href="/search?query=a">Studio A • 2026-07-17</a></div>"#,
      #"<div class="subtitle"><a href="/search?query=a">Studio A</a> • <span class="subtitle-time">2026-07-17</span></div>"#,
      #"<div class="subtitle"><a href="/search?query=a">Studio A</a><span>2026-07-17</span></div>"#,
      #"<div class="subtitle"><a href="/search?query=a"><span>Studio A</span></a><span>2026-07-17</span></div>"#,
    ]
  )
  func cardSubtitle(subtitle: String) throws {
    let html = """
      <div class="content-padding-new">
        <div class="horizontal-card">
          <a href="/watch?v=2001"><img src="/covers/2001.jpg"><div class="title">Card</div></a>
          \(subtitle)
        </div>
      </div>
      """
    let video = try #require(try parser.parseSearch(html).first)
    #expect(video.artist == "Studio A")
    #expect(video.uploadTime == "2026-07-17")
  }

  // MARK: - Quality labels (Han1meViewer 9b0e9e2f)

  @Test("2160 sources are labelled 4K and qualities sort from high to low")
  func fourKQuality() throws {
    let video = try parseVideo(
      sources: """
        <source src="https://media.example.invalid/720.mp4" size="720">
        <source src="https://media.example.invalid/2160.mp4" size="2160">
        <source src="https://media.example.invalid/x.mp4" size="">
        <source src="https://media.example.invalid/1080.mp4" size="1080">
        """)

    #expect(video.resolutions.map(\.quality) == ["4K", "1080P", "720P", "Unknown"])
    #expect(video.resolutions.map(\.height) == [2160, 1080, 720, nil])
  }

  // MARK: - Playlist items (Han1meViewer 6445ca11)

  @Test("playlist cards expose the item id used for deletion")
  func playlistItemIDs() throws {
    let html = """
      <div class="playlist-video-list">
        <div class="user-tab-item-wrapper" id="playlist-item-77">
          <div class="horizontal-card"><a href="/watch?v=3001"><img src="/c.jpg"><div class="title">A</div></a></div>
        </div>
        <div class="user-tab-item-wrapper">
          <div class="horizontal-card"><a href="/watch?v=3002"><img src="/d.jpg"><div class="title">B</div></a></div>
        </div>
      </div>
      """
    let page = try parser.parsePlaylistItems(html)

    #expect(page.videos.map(\.videoCode) == ["3001", "3002"])
    #expect(page.videos.map(\.playlistItemID) == ["77", nil])

    let url = try HanaEndpoint.playlistItem(id: "77").url(relativeTo: URL(string: "https://example.invalid/")!)
    #expect(url.absoluteString == "https://example.invalid/playlist/items/77")
  }

  // MARK: - Helpers

  private func commentBlock(id: String, index: Int) -> String {
    """
    <div class="comment-item-block" data-comment-id="\(id)">
      <a href="/user/1"><img class="img-circle" src="https://media.example.invalid/avatar-\(index).jpg"></a>
      <div class="comment-index-text"><a href="/user/1">用户\(index)</a><span style="color:gray">\(index)小時前</span></div>
      <div class="comment-index-text">评论内容\(index)</div>
      <span class="report-btn" data-reportable-id="\(id)" data-reportable-type="comment">more_vert</span>
      <div id="comment-like-form-wrapper">
        <span style="x">thumb_up</span><span style="x">\(index)</span>
        <input id="foreign_id" name="foreign_id" value="\(id)">
        <input id="is_positive" name="is_positive" value="1">
      </div>
      \(index == 1 ? "<div class=\"load-replies-btn\">查看 3 則回覆</div>" : "")
      <div id="reply-section-wrapper-9\(id)"></div>
    </div>
    """
  }

  private func commentsJSON(_ html: String) throws -> String {
    try jsonString(["comments": html])
  }

  private func jsonString(_ object: [String: Any]) throws -> String {
    String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
  }

  private func parseVideo(sources: String, extraBody: String = "") throws -> HanimeVideo {
    let html = """
      <!doctype html>
      <html><head><title>Example</title></head><body>
      <h1 id="shareBtn-title">Example Video</h1>
      <video id="player" poster="https://media.example.invalid/poster.jpg">
      \(sources)
      </video>
      \(extraBody)
      </body></html>
      """
    return try parser.parseVideo(html, videoCode: "1000")
  }
}
