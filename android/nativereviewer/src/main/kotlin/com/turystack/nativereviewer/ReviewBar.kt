package com.turystack.nativereviewer

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Application
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.text.SpannableString
import android.text.Spanned
import android.text.style.ReplacementSpan
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import android.view.Window
import android.view.WindowManager
import android.widget.TextView
import androidx.activity.ComponentDialog
import androidx.annotation.RequiresApi
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.ComposeView
import androidx.core.graphics.drawable.toDrawable
import androidx.core.view.WindowCompat
import kotlin.math.abs
import kotlin.math.max
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** The button, in a window of its own as small as it: the app keeps every other touch. */
@RequiresApi(Build.VERSION_CODES.Q)
internal class ReviewBar(private val app: String, private val api: ReviewApi) : Application.ActivityLifecycleCallbacks {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var button: TextView? = null
    private var following: Job? = null
    private var isOpen = false
    private var path = "/"
    private var place: Pair<Int, Int>? = null

    override fun onActivityPostCreated(activity: Activity, savedInstanceState: Bundle?) {
        activity.findViewById<ViewGroup>(android.R.id.content)?.let(ComponentNames::follow)
    }

    override fun onActivityResumed(activity: Activity) {
        following?.cancel()
        following = scope.launch {
            var waits = 0
            while (true) {
                if (!isOpen) {
                    if (waits <= 0) waits = if (refresh(activity)) TICKS_THERE else TICKS_GONE
                    waits -= 1
                    stayOnTop(activity)
                }
                delay(TICK_MS)
            }
        }
    }

    override fun onActivityPaused(activity: Activity) {
        following?.cancel()
        hide(activity)
    }

    /** The button is only there while the server is. */
    private suspend fun refresh(activity: Activity): Boolean = try {
        val page = api.page(app, path)
        val view = button ?: button(activity).also { show(activity, it) }
        view.text = label(activity, page)
        view.contentDescription = "Review this screen, ${ReviewWords.marks(page.open).lowercase()} open, ${page.check} to check"
        true
    } catch (_: ReviewFailure) {
        hide(activity)
        false
    }

    private fun colors(activity: Activity) =
        if (activity.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES) DarkInk else LightInk

    /** With what is there to check, or else what is open. */
    private fun label(activity: Activity, page: PageState): CharSequence {
        val count = if (page.check > 0) page.check else page.open
        if (count == 0) return "Review"
        val colors = colors(activity)
        val (ink, back) = if (page.check > 0) colors.doneInk to colors.done else colors.pen to colors.paper
        return SpannableString("Review  $count").apply {
            setSpan(CountSpan(ink.toArgb(), back.toArgb(), activity.resources.displayMetrics.density), 8, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
    }

    private fun show(activity: Activity, view: TextView) {
        val decor = activity.window.decorView
        val (x, y) = place ?: ((decor.width * 0.72).toInt() to (decor.height * 0.7).toInt())
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.TYPE_APPLICATION,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN, PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            this.x = x
            this.y = y
            title = "Review"
        }
        activity.windowManager.addView(view, params)
        button = view
    }

    private fun hide(activity: Activity) {
        button?.let { activity.windowManager.removeViewImmediate(it) }
        button = null
    }

    /** A dialog opens over the button: it goes back on top, so that the dialog can be marked. */
    private fun stayOnTop(activity: Activity) {
        val view = button?.takeIf { it.isAttachedToWindow } ?: return
        if (android.view.inspector.WindowInspector.getGlobalWindowViews().lastOrNull { it.isShown } === view) return
        activity.windowManager.removeViewImmediate(view)
        show(activity, view)
    }

    @SuppressLint("ClickableViewAccessibility", "SetTextI18n")
    private fun button(activity: Activity) = TextView(activity).apply {
        val density = resources.displayMetrics.density
        val slop = ViewConfiguration.get(activity).scaledTouchSlop
        contentDescription = "Review this screen"
        gravity = Gravity.CENTER
        minHeight = (48 * density).toInt()
        minWidth = (84 * density).toInt()
        setPadding((16 * density).toInt(), 0, (16 * density).toInt(), 0)
        setTextColor(colors(activity).penInk.toArgb())
        typeface = Typeface.DEFAULT_BOLD
        textSize = 13f
        background = GradientDrawable().apply {
            cornerRadius = 14 * density
            setColor(colors(activity).pen.toArgb())
            setStroke(density.toInt(), colors(activity).paper.toArgb())
        }
        setOnClickListener { open(activity) }
        var start = 0f to 0f
        var origin = 0 to 0
        var isDragging = false
        setOnTouchListener { view, event ->
            val params = view.layoutParams as WindowManager.LayoutParams
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    start = event.rawX to event.rawY
                    origin = params.x to params.y
                    isDragging = false
                }
                MotionEvent.ACTION_MOVE -> {
                    val x = (event.rawX - start.first).toInt()
                    val y = (event.rawY - start.second).toInt()
                    isDragging = isDragging || abs(x) > slop || abs(y) > slop
                    if (isDragging) {
                        val decor = activity.window.decorView
                        params.x = (origin.first + x).coerceIn(0, maxOf(0, decor.width - view.width))
                        params.y = (origin.second + y).coerceIn(0, maxOf(0, decor.height - view.height))
                        place = params.x to params.y
                        activity.windowManager.updateViewLayout(view, params)
                    }
                }
                MotionEvent.ACTION_UP -> if (!isDragging) view.performClick()
            }
            true
        }
    }

    private fun open(activity: Activity) {
        if (isOpen) return
        isOpen = true
        scope.launch {
            val reading = ScreenReader.read(app, activity, button)
            if (activity.isFinishing || activity.isDestroyed) {
                isOpen = false
                return@launch
            }
            path = reading.screen.path
            hide(activity)
            show(activity, ReviewState(api, reading, scope))
        }
    }

    private fun show(activity: Activity, state: ReviewState) {
        val dialog = ComponentDialog(activity, android.R.style.Theme_DeviceDefault_NoActionBar)
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE)
        dialog.window?.apply {
            setBackgroundDrawable(Color.BLACK.toDrawable())
            setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT)
            // The picture is of the whole screen, under the bars: so is what shows it.
            WindowCompat.setDecorFitsSystemWindows(this, false)
            WindowCompat.getInsetsController(this, decorView).apply {
                isAppearanceLightStatusBars = colors(activity) === LightInk
                isAppearanceLightNavigationBars = isAppearanceLightStatusBars
            }
            attributes = attributes.apply { layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES }
            setWindowAnimations(0)
        }
        dialog.setContentView(ComposeView(activity).apply { setContent { ReviewSurface(state, onClose = dialog::dismiss) } })
        dialog.setOnDismissListener { isOpen = false }
        dialog.show()
    }

    override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) = Unit

    override fun onActivityStarted(activity: Activity) = Unit

    override fun onActivityStopped(activity: Activity) = Unit

    override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit

    override fun onActivityDestroyed(activity: Activity) = Unit

    private companion object {
        const val TICK_MS = 500L
        const val TICKS_THERE = 10
        const val TICKS_GONE = 30
    }
}

/** A number in a capsule, in the middle of a text. */
private class CountSpan(private val ink: Int, private val back: Int, private val density: Float) : ReplacementSpan() {
    override fun getSize(paint: Paint, text: CharSequence, start: Int, end: Int, metrics: Paint.FontMetricsInt?): Int =
        max(20 * density, paint.measureText(text, start, end) + 12 * density).toInt()

    override fun draw(canvas: Canvas, text: CharSequence, start: Int, end: Int, x: Float, top: Int, y: Int, bottom: Int, paint: Paint) {
        val width = getSize(paint, text, start, end, null)
        val middle = y + (paint.ascent() + paint.descent()) / 2
        val shape = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = back }
        canvas.drawRoundRect(x, middle - 10 * density, x + width, middle + 10 * density, 10 * density, 10 * density, shape)
        val number = Paint(paint).apply { color = ink }
        canvas.drawText(text, start, end, x + (width - paint.measureText(text, start, end)) / 2, y.toFloat(), number)
    }
}
