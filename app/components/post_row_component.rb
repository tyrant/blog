# frozen_string_literal: true

# A post as a row: date, title and topics beside a square picture. On phones
# rows stack into big tiles with the picture on top.
class PostRowComponent < PostCardComponent
  with_collection_parameter :post
end
