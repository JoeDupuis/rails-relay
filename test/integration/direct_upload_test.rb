require "test_helper"

class DirectUploadTest < ActionDispatch::IntegrationTest
  test "nobody can create a blob through the Active Storage direct upload endpoint" do
    assert_no_difference -> { ActiveStorage::Blob.count } do
      post "/rails/active_storage/direct_uploads", params: { blob: { filename: "a.txt", byte_size: 1, checksum: Digest::MD5.base64digest("a"), content_type: "text/plain" } }, as: :json
    end

    assert_response :not_found
  end
end
