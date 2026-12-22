#!/usr/bin/env python3
"""Generate app icon for Photo Dedup application."""

from PIL import Image, ImageDraw
import os
import math

def create_icon(size):
    """Create a photo dedup icon at the specified size.

    Design: Two overlapping photo frames with a checkmark badge,
    representing finding and removing duplicate photos.
    """
    # Create RGBA image with transparent background
    img = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    # Scale factor for all elements
    scale = size / 1024.0

    # Colors
    bg_gradient_top = (66, 133, 244)      # Google blue
    bg_gradient_bottom = (25, 103, 210)   # Darker blue
    photo_frame_1 = (255, 255, 255)       # White
    photo_frame_2 = (240, 240, 245)       # Slightly off-white
    photo_content_1 = (76, 175, 80)       # Green (landscape)
    photo_content_2 = (255, 193, 7)       # Amber (landscape)
    badge_bg = (76, 175, 80)              # Green badge
    badge_check = (255, 255, 255)         # White checkmark
    shadow_color = (0, 0, 0, 60)          # Semi-transparent shadow

    # Draw rounded rectangle background with gradient effect
    padding = int(80 * scale)
    corner_radius = int(180 * scale)

    # Create gradient background
    for y in range(size):
        ratio = y / size
        r = int(bg_gradient_top[0] * (1 - ratio) + bg_gradient_bottom[0] * ratio)
        g = int(bg_gradient_top[1] * (1 - ratio) + bg_gradient_bottom[1] * ratio)
        b = int(bg_gradient_top[2] * (1 - ratio) + bg_gradient_bottom[2] * ratio)
        draw.line([(padding, y), (size - padding, y)], fill=(r, g, b, 255))

    # Create mask for rounded corners
    mask = Image.new('L', (size, size), 0)
    mask_draw = ImageDraw.Draw(mask)
    mask_draw.rounded_rectangle(
        [padding, padding, size - padding, size - padding],
        radius=corner_radius,
        fill=255
    )

    # Apply mask to create rounded corners
    bg_layer = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    bg_draw = ImageDraw.Draw(bg_layer)

    # Redraw gradient on bg_layer
    for y in range(padding, size - padding):
        ratio = (y - padding) / (size - 2 * padding)
        r = int(bg_gradient_top[0] * (1 - ratio) + bg_gradient_bottom[0] * ratio)
        g = int(bg_gradient_top[1] * (1 - ratio) + bg_gradient_bottom[1] * ratio)
        b = int(bg_gradient_top[2] * (1 - ratio) + bg_gradient_bottom[2] * ratio)
        bg_draw.line([(0, y), (size, y)], fill=(r, g, b, 255))

    bg_layer.putalpha(mask)
    img = Image.alpha_composite(img, bg_layer)
    draw = ImageDraw.Draw(img)

    # Photo frame dimensions
    frame_width = int(380 * scale)
    frame_height = int(320 * scale)
    frame_corner = int(20 * scale)
    content_margin = int(25 * scale)

    # Back photo (slightly rotated appearance via offset)
    back_x = int(280 * scale)
    back_y = int(280 * scale)

    # Draw shadow for back photo
    shadow_offset = int(8 * scale)
    draw.rounded_rectangle(
        [back_x + shadow_offset, back_y + shadow_offset,
         back_x + frame_width + shadow_offset, back_y + frame_height + shadow_offset],
        radius=frame_corner,
        fill=(0, 0, 0, 40)
    )

    # Back photo frame
    draw.rounded_rectangle(
        [back_x, back_y, back_x + frame_width, back_y + frame_height],
        radius=frame_corner,
        fill=photo_frame_2
    )

    # Back photo content (simple landscape with amber sky)
    content_x1 = back_x + content_margin
    content_y1 = back_y + content_margin
    content_x2 = back_x + frame_width - content_margin
    content_y2 = back_y + frame_height - content_margin

    # Sky portion
    sky_height = int((content_y2 - content_y1) * 0.6)
    draw.rectangle(
        [content_x1, content_y1, content_x2, content_y1 + sky_height],
        fill=(255, 213, 79)  # Light amber sky
    )
    # Ground portion
    draw.rectangle(
        [content_x1, content_y1 + sky_height, content_x2, content_y2],
        fill=(139, 195, 74)  # Light green ground
    )

    # Front photo (main, more prominent)
    front_x = int(360 * scale)
    front_y = int(380 * scale)

    # Draw shadow for front photo
    draw.rounded_rectangle(
        [front_x + shadow_offset, front_y + shadow_offset,
         front_x + frame_width + shadow_offset, front_y + frame_height + shadow_offset],
        radius=frame_corner,
        fill=(0, 0, 0, 50)
    )

    # Front photo frame
    draw.rounded_rectangle(
        [front_x, front_y, front_x + frame_width, front_y + frame_height],
        radius=frame_corner,
        fill=photo_frame_1
    )

    # Front photo content (landscape with green nature theme)
    content_x1 = front_x + content_margin
    content_y1 = front_y + content_margin
    content_x2 = front_x + frame_width - content_margin
    content_y2 = front_y + frame_height - content_margin

    # Sky portion (blue)
    sky_height = int((content_y2 - content_y1) * 0.55)
    draw.rectangle(
        [content_x1, content_y1, content_x2, content_y1 + sky_height],
        fill=(135, 206, 235)  # Sky blue
    )
    # Mountain/hill
    mountain_points = [
        (content_x1, content_y1 + sky_height),
        (content_x1 + int(80 * scale), content_y1 + int(sky_height * 0.6)),
        (content_x1 + int(160 * scale), content_y1 + sky_height),
        (content_x2 - int(100 * scale), content_y1 + int(sky_height * 0.4)),
        (content_x2, content_y1 + int(sky_height * 0.7)),
        (content_x2, content_y1 + sky_height),
    ]
    draw.polygon(mountain_points, fill=(100, 181, 246))  # Light blue mountain

    # Ground portion
    draw.rectangle(
        [content_x1, content_y1 + sky_height, content_x2, content_y2],
        fill=(76, 175, 80)  # Green ground
    )

    # Draw checkmark badge (bottom right corner)
    badge_size = int(220 * scale)
    badge_x = int(720 * scale)
    badge_y = int(620 * scale)

    # Badge shadow
    draw.ellipse(
        [badge_x + int(6 * scale), badge_y + int(6 * scale),
         badge_x + badge_size + int(6 * scale), badge_y + badge_size + int(6 * scale)],
        fill=(0, 0, 0, 60)
    )

    # Badge circle
    draw.ellipse(
        [badge_x, badge_y, badge_x + badge_size, badge_y + badge_size],
        fill=badge_bg
    )

    # Badge border (white ring)
    border_width = int(8 * scale)
    draw.ellipse(
        [badge_x + border_width, badge_y + border_width,
         badge_x + badge_size - border_width, badge_y + badge_size - border_width],
        fill=badge_bg
    )

    # Draw checkmark
    check_margin = int(55 * scale)
    check_x = badge_x + check_margin
    check_y = badge_y + check_margin
    check_size = badge_size - 2 * check_margin

    # Checkmark points (as thick lines)
    line_width = int(18 * scale)

    # Short leg of checkmark
    start1 = (check_x + int(check_size * 0.15), check_y + int(check_size * 0.5))
    mid = (check_x + int(check_size * 0.4), check_y + int(check_size * 0.75))
    # Long leg of checkmark
    end = (check_x + int(check_size * 0.85), check_y + int(check_size * 0.25))

    draw.line([start1, mid], fill=badge_check, width=line_width)
    draw.line([mid, end], fill=badge_check, width=line_width)

    # Draw circles at joints for smooth corners
    joint_radius = line_width // 2
    draw.ellipse([start1[0] - joint_radius, start1[1] - joint_radius,
                  start1[0] + joint_radius, start1[1] + joint_radius], fill=badge_check)
    draw.ellipse([mid[0] - joint_radius, mid[1] - joint_radius,
                  mid[0] + joint_radius, mid[1] + joint_radius], fill=badge_check)
    draw.ellipse([end[0] - joint_radius, end[1] - joint_radius,
                  end[0] + joint_radius, end[1] + joint_radius], fill=badge_check)

    return img


def main():
    """Generate all icon sizes and create iconset."""
    # macOS iconset sizes
    sizes = [
        (16, '16x16'),
        (32, '16x16@2x'),
        (32, '32x32'),
        (64, '32x32@2x'),
        (128, '128x128'),
        (256, '128x128@2x'),
        (256, '256x256'),
        (512, '256x256@2x'),
        (512, '512x512'),
        (1024, '512x512@2x'),
    ]

    # Create iconset directory
    iconset_dir = 'AppIcon.iconset'
    os.makedirs(iconset_dir, exist_ok=True)

    # Generate all sizes
    print("Generating icon sizes...")
    for pixel_size, name in sizes:
        print(f"  Creating icon_{name}.png ({pixel_size}x{pixel_size})")
        icon = create_icon(pixel_size)
        icon.save(os.path.join(iconset_dir, f'icon_{name}.png'), 'PNG')

    print(f"\nIconset created: {iconset_dir}/")
    print("\nTo create .icns file, run:")
    print(f"  iconutil -c icns {iconset_dir}")


if __name__ == '__main__':
    main()
