json.id @comment.id
json.author_id @comment.user_id
json.author_name @comment.user&.name
json.content @comment.content
json.created_at @comment.created_at
